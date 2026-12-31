import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
public import OpenSkyPerception
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPerceptionSenseAdapter` reads from the session.
@MainActor
public protocol AIPerceptionSenseHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var crimeWorld: any CrimeWorldPort { get }
    var dragonFlightWorld: any DragonFlightWorldPort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var progression: any ProgressionPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIPerceptionSenseAdapter {
    public let game: any AIPerceptionSenseHost
    public let detectionSense: AIDetectionSenseAdapter
    let bodyPoints: AIBodyPointsAdapter
}

extension AIPerceptionSenseAdapter {
    public func perceptionCandidates() -> [PerceptionCandidate] {
        perceptionCandidates { _, _ in true }.fresh
    }

    /// Builds a candidate only for an actor `isDue` asks for; the rest are listed by key.
    func perceptionCandidates(
        isDue: (ReferenceKey, SIMD3<Float>) -> Bool
    ) -> (present: [ReferenceKey], fresh: [PerceptionCandidate]) {
        let actors = game.actorWorld.combatActors()
        let due = actors.filter { isDue($0.key, $0.feet) }
        guard !due.isEmpty else {
            return (present: actors.map(\.key), fresh: [])
        }
        let readouts = game.packages.readouts().filter { $0.currentPackage != nil }
        let packaged = Set(readouts.map(\.actor))
        let sleepers = Set(readouts.filter { $0.procedure == .sleep }.map(\.actor))
        let isExterior = game.streamer.interiorScene == nil
        let fresh = due.map { actor in
            var observer = PerceptionObserver(
                key: actor.key,
                feet: actor.feet,
                eye: bodyPoints.points(of: actor.key, feet: actor.feet).eye,
                facing: actor.yaw,
                isExterior: isExterior,
                label: actor.label,
                sneakSkill: detectionSense.sneakSkill(of: actor.key)
            )
            observer.isSleeping = sleepers.contains(actor.key)
            observer.isFlying = game.dragonFlightWorld.isFlying(actor.key)
            observer.blindness = detectionSense.blindness(of: actor.key)
            observer.hasNightEye = detectionSense.hasNightEye(actor.key)
            observer.combatTarget = game.combat.loop?.combatTarget(of: actor.key)
            observer.ambush = game.packages.ambushArea(of: actor.key).map(detectionArea)
            let reaction = game.factions.reaction(of: actor.key, toward: .player)
            observer.isOffStealthMeter = game.crimeWorld.isOffStealthMeter(actor.key)
            observer.isFriendToPlayer = reaction == .ally || reaction == .friend
            return PerceptionCandidate(
                observer: observer,
                isDead: actor.isDead,
                isHostile: game.factions.hostility(of: actor.key) == .hostile,
                isEngaged: game.combat.loop?.phase(of: actor.key)?.isEngaged == true,
                hasPackage: packaged.contains(actor.key)
            )
        }
        return (present: actors.map(\.key), fresh: fresh)
    }

    /// A place at an activator with a trigger volume is that volume.
    func detectionArea(_ area: PackageAmbushArea) -> DetectionAmbushArea {
        switch area {
        case .everyone: return .everyone
        case let .within(center, radius, reference):
            let point = ModelBounds(min: center, max: center)
            let volumes = game.streamer.collision.triggerCandidates(overlapping: point).filter {
                $0.reference == reference
            }
            return volumes.isEmpty
                ? .within(center: center, radius: radius) : .holding(actors(in: volumes))
        case .unmatched: return .unmatched
        }
    }

    private func actors(in volumes: [TriggerVolume]) -> Set<ReferenceKey> {
        var bodies = game.actorWorld.combatActors().map {
            ($0.key, TriggerBody.upright($0.capsule, feet: $0.feet))
        }
        if let session = game.gameSession {
            let feet = session.locomotion.status.feetPosition
            bodies.append((.player, .upright(session.walkController.capsule, feet: feet)))
        }
        return Set(bodies.filter { _, body in volumes.contains(where: body.intersects) }.map(\.0))
    }

    /// The player, then each NPC that another NPC attacks on sight.
    public func perceptionTargets() -> [PerceptionTarget] {
        guard let gameSession = game.gameSession else { return [] }
        var targets = [playerTarget(gameSession.locomotion)] + actorTargets()
        let flying = Dictionary(grouping: game.combat.liveProjectiles, by: \.shooter)
        for index in targets.indices {
            let key = targets[index].key
            targets[index].projectiles = flying[key]?.map(\.state.position) ?? []
            targets[index].isInCombat = key == .player
                ? game.combat.loop?.isPlayerInCombat == true
                : game.combat.loop?.phase(of: key)?.isEngaged == true
        }
        return targets
    }

    public func perceptionActorPairs() -> [DetectionPairKey] {
        watchedPairs.sorted().map { DetectionPairKey(observer: $0.observer, target: $0.target) }
    }

    /// The NPC pairs of the fight rules, each guard with its suspects, each fighter with the
    /// targets of its group, and the pairs a look asked about.
    private var watchedPairs: Set<CombatFoePair> {
        let guards = game.packages.guardSuspects.flatMap { guardKey, suspects in
            suspects.map { CombatFoePair(observer: guardKey, target: $0) }
        }
        let asked = (game.perception.runtime?.askedActorPairs ?? []).map {
            CombatFoePair(observer: $0.observer, target: $0.target)
        }
        let grouped = perceptionGroups().flatMap { group in
            group.members.flatMap { member in
                group.targets.filter { $0 != .player && $0 != member }
                    .map { CombatFoePair(observer: member, target: $0) }
            }
        }
        return (game.combat.loop?.watchedPairs ?? [])
            .union(guards).union(asked).union(grouped)
    }

    public func perceptionGroups() -> [PerceptionGroup] {
        game.combat.loop?.perceptionGroups ?? []
    }

    /// Every loaded actor is at the High process level. The others stand where the world state
    /// has them.
    func distantPairs(
        storedPlace: (ReferenceKey) -> OffscreenPlace?
    ) -> [PerceptionDistantPair] {
        let groups = perceptionGroups()
        let loaded = Dictionary(
            game.actorWorld.combatActors().map { ($0.key, $0.feet) }
        ) { first, _ in first }
        let isHigh = { (key: ReferenceKey) in key == .player || loaded[key] != nil }
        guard groups.contains(where: { !$0.members.allSatisfy(isHigh) }) else { return [] }
        let here = SceneSpace(
            location: game.streamer.currentCellLocation,
            worldspace: game.streamer.residentWorldspace
        )
        func place(_ key: ReferenceKey) -> (feet: SIMD3<Float>, space: SceneSpace?)? {
            if isHigh(key) {
                return (loaded[key] ?? game.gameSession?.locomotion.status.feetPosition)
                    .map { ($0, here) }
            }
            return storedPlace(key).map {
                ($0.point, SceneSpace(location: $0.location, worldspace: $0.worldspace))
            }
        }
        return groups.flatMap { group in
            group.members.filter { !isHigh($0) }.flatMap { member -> [PerceptionDistantPair] in
                guard let own = place(member), own.space != nil else { return [] }
                return group.targets.compactMap { target in
                    guard target != member, let its = place(target), its.space == own.space
                    else { return nil }
                    return PerceptionDistantPair(
                        pair: DetectionPairKey(observer: member, target: target),
                        distance: simd_distance(own.feet, its.feet), targetFeet: its.feet,
                        isTargetHigh: isHigh(target)
                    )
                }
            }
        }
    }

    /// The player looks and listens by the same rules, with the player rule on its skill.
    public func perceptionPlayer() -> PerceptionObserver? {
        guard let status = game.gameSession?.locomotion.status else { return nil }
        var observer = PerceptionObserver(
            key: .player,
            feet: status.feetPosition,
            eye: bodyPoints.playerPoints(status: status).eye,
            facing: status.yaw,
            isExterior: game.streamer.interiorScene == nil,
            name: "Player",
            sneakSkill: detectionSense.playerEffectiveSneak()
                ?? detectionSense.sneakSkill(of: .player)
        )
        observer.blindness = detectionSense.blindness(of: .player)
        observer.hasNightEye = detectionSense.hasNightEye(.player)
        observer.combatTarget = game.combat.loop?.combatTarget(of: .player)
        observer.isOffStealthMeter = true
        return observer
    }

    private func actorTargets() -> [PerceptionTarget] {
        let wanted = Set(watchedPairs.map(\.target))
        // A witness of a killing asks about the body.
        let asked = Set((game.perception.runtime?.askedActorPairs ?? []).map(\.target))
        guard !wanted.isEmpty else { return [] }
        return game.actorWorld.combatActors()
            .filter { wanted.contains($0.key) && (!$0.isDead || asked.contains($0.key)) }
            .map { actor in
                let body = bodyPoints.points(of: actor.key, feet: actor.feet)
                var target = PerceptionTarget(
                    key: actor.key, feet: actor.feet, body: body,
                    isSneaking: game.actorWorld.isSneaking(actor.key),
                    traits: detectionSense.actorDetectionTraits(
                        of: actor.key, middle: body.middle
                    ),
                    name: actor.name
                )
                target.bodyRadius = actor.capsule.radius * actor.scale
                target.bodyHeight = actor.capsule.height * actor.scale
                return target
            }
    }

    /// The player's gait for detection, from its present speed.
    private func playerGait(_ locomotion: any LocomotionBridgePort) -> LocomotionGait? {
        let speed = simd_length(locomotion.status.horizontalVelocity)
        guard speed >= DetectionGait.movingSpeed else { return nil }
        let settings = game.perception.runtime?.settings ?? .synthetic
        let speeds = locomotion.walkRunSpeeds
        return DetectionGait.gait(
            of: locomotion.status.gait, speed: speed,
            isRunning: CombatWalkRunSpeeds(walk: speeds.walk, run: speeds.run)
                .isRunning(at: speed, share: settings.runningShare)
        )
    }

    private func playerTarget(_ locomotion: any LocomotionBridgePort) -> PerceptionTarget {
        let status = locomotion.status
        let body = bodyPoints.playerPoints(status: status)
        var target = PerceptionTarget(
            key: .player,
            feet: status.feetPosition,
            body: body,
            gait: playerGait(locomotion),
            isSneaking: status.gait == .sneak,
            traits: detectionSense.playerDetectionTraits(middle: body.middle),
            name: "Player"
        )
        let capsule = game.gameSession?.walkController.capsule ?? .standard
        target.bodyRadius = capsule.radius
        target.bodyHeight = capsule.height
        return target
    }

    public func perceptionHasLineOfSight(
        from origin: SIMD3<Float>,
        to destination: SIMD3<Float>
    ) -> Bool {
        let streamer = game.streamer
        let offset = destination - origin
        let distance = simd_length(offset)
        guard
            distance.isFinite, distance > 0,
            let ray = InteractionRay(origin: origin, direction: offset, maximumDistance: distance)
        else { return true }
        return !streamer.staticCollisionBlocks(ray: ray)
    }

    public func run(_ commands: [PerceptionCommand]) {
        for case let .reportSneakSkillUse(amount, actor) in commands {
            _ = game.progression.reportSkillUse(
                SkillUseEvent(actor: actor, action: .hidden, amount: amount)
            )
        }
    }
}

extension AIPerceptionSenseAdapter {
    /// What `GetLightLevel` returns for `key`: 0 for an actor that is not loaded.
    func scriptLightLevel(of key: ReferenceKey) -> Float {
        points(of: key).map { detectionSense.scriptLightLevel(of: key, middle: $0.middle) } ?? 0
    }

    /// Whether it is dark for a fighter. Never in a public or an owned cell.
    func combatIsDark(for key: ReferenceKey) -> Bool {
        guard !game.crime.isPublicOrOwned(cellOf: key), let points = points(of: key)
        else { return false }
        return detectionSense.isDark(for: key, middle: points.middle)
    }

    /// The body points of the player or of a loaded actor.
    func points(of key: ReferenceKey) -> ActorBodyPoints? {
        key == .player
            ? (game.gameSession?.locomotion.status).map { bodyPoints.playerPoints(status: $0) }
            : game.actorWorld.combatActor(key: key).map {
                bodyPoints.points(of: key, feet: $0.feet)
            }
    }

    func hasClearLine(from observer: ReferenceKey, toBodyOf target: ReferenceKey) -> Bool {
        guard let eye = points(of: observer)?.eye, let body = points(of: target) else {
            return false
        }
        return [body.eye, body.upper, body.middle, body.lower].contains {
            perceptionHasLineOfSight(from: eye, to: $0)
        }
    }

    /// The current combat target is aimed at where the shooter sees it now, else in the
    /// middle. See docs/skyrim/ai/body-points.md#the-aim-point-of-an-npc.
    func combatAimPoint(
        at target: ReferenceKey, by shooter: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>? {
        guard let points = points(of: target) else { return nil }
        guard !aimsLow else { return points.lower }
        guard game.combat.loop?.combatTarget(of: shooter) == target else { return points.upper }
        let seen = game.perception.runtime?.clearSightPoint(of: target, by: shooter)
        return points[seen ?? .middle]
    }

    /// The noise of an aim moves from the middle to either end, and from an end to the middle
    /// (docs/skyrim/combat/archery.md#body-points).
    func combatAimDrifts(
        at target: ReferenceKey, by shooter: ReferenceKey
    ) -> [SIMD3<Float>] {
        guard
            let points = points(of: target),
            game.combat.loop?.combatTarget(of: shooter) == target,
            let seen = game.perception.runtime?.clearSightPoint(of: target, by: shooter)
        else { return [] }
        let others = seen == .middle ? [points.upper, points.lower] : [points.middle]
        return others.map { $0 - points[seen] }
    }
}
