import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
public import OpenSkyBehavior
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// What `CombatMotionAdapter` reads from the session.
@MainActor
public protocol CombatMotionHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var aiWorld: any AIWorldPort { get }
    var audio: any AudioPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var headTracking: any HeadTrackingPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var packages: any PackagePort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatMotionAdapter {
    public let game: any CombatMotionHost
    public let impactEffects: CombatImpactEffectsAdapter
    public let speeds: CombatBodySpeedsAdapter
}

extension CombatMotionAdapter {
    public func packageIgnoresCombat(_ key: ReferenceKey) -> Bool {
        game.packages.ignoresCombat(key)
    }

    public func isAIDisabled(_ key: ReferenceKey) -> Bool {
        game.aiWorld.isAIDisabled(key)
    }

    public var isSceneComplex: Bool {
        game.gameSession?.isSceneComplex == true
    }

    /// An actor whose AI a script turned off keeps its weapon as it is.
    public func packageWeaponDrawnActors() -> Set<ReferenceKey> {
        game.packages.weaponDrawnActors().filter { !game.aiWorld.isAIDisabled($0) }
    }

    public func combatAimPoint(
        at target: ReferenceKey, by shooter: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>? {
        game.aiWorld.combatAimPoint(at: target, by: shooter, aimsLow: aimsLow)
    }

    public func combatAimDrifts(
        at target: ReferenceKey, by shooter: ReferenceKey
    ) -> [SIMD3<Float>] {
        game.aiWorld.combatAimDrifts(at: target, by: shooter)
    }

    public func packageHoldPlace(of key: ReferenceKey) -> CombatHoldPlace? {
        game.packages.combatHoldPlace(of: key)
    }

    public func isKnockedDown(_ key: ReferenceKey) -> Bool {
        game.ragdoll.knockdowns.isKnockedDown(key)
    }

    public func isRagdolling(_ key: ReferenceKey) -> Bool {
        game.ragdoll.runtime?.world.isRagdolling(key) == true
    }

    @discardableResult
    public func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
        var request = ActorMoveRequest(key, to: point)
        request.isCombat = true
        return start(request)
    }

    @discardableResult
    public func moveActor(
        _ key: ReferenceKey,
        to point: SIMD3<Float>,
        pace: CombatPace?
    ) -> Bool {
        guard let pace else { return moveActor(key, to: point) }
        return start(Self.request(key, to: point, pace: pace))
    }

    /// A fighter does not steer round its target.
    func start(_ request: ActorMoveRequest) -> Bool {
        var request = request
        request.limits.ignoredActor = impactEffects.game.combat.loop?
            .combatTarget(of: request.actor)
        return recorded(game.streamer.actors.moveActor(request), for: request.actor)
    }

    /// `state packages` shows a combat move's result as `lastMove`, as it does a package's.
    func recorded(_ result: NPCMoveCommandResult, for key: ReferenceKey) -> Bool {
        game.packages.recordMove(result, for: key)
        guard result == .started else { return false }
        // The fight takes the walker over from the package.
        game.packages.movementSettled(actor: key, reason: .halt)
        return true
    }

    /// A fighter turns until it is within the combat aim tolerance of the point.
    public func faceActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
        PlacementCalls(owner: self).faceActor(key, toward: point)
    }

    public func turnActor(_ key: ReferenceKey, toHeading heading: Float, as turn: CombatTurn) {
        CombatStandingTurns(game: game).turnActor(key, toHeading: heading, as: turn)
    }

    public func stopActor(_ key: ReferenceKey) {
        game.streamer.stopActor(key)
    }

    public func resumePackage(for key: ReferenceKey) {
        game.packages.resume(key)
    }

    /// True when the graph declared a home for the event, which is the graph's
    /// own answer rather than an assumption.
    @discardableResult
    public func raisePlayerGraphEvent(_ name: String) -> Bool {
        guard let gameSession = game.gameSession else { return false }
        gameSession.locomotion.raise(name)
        return gameSession.locomotion.status.raisedEvents.contains(name)
    }

    public func writePlayerGraphVariable(_ value: BehaviorVariableValue, named name: String) {
        game.gameSession?.locomotion.write(value, to: name)
    }

    @discardableResult
    public func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool {
        game.actorGraphs.raise(name, on: key)
    }

    public func actorGraphVariable(
        named name: String, on key: ReferenceKey
    ) -> BehaviorVariableValue? {
        guard key != .player else {
            return game.gameSession?.locomotion.graph?.variable(named: name)
        }
        return game.actorGraphs.variable(named: name, on: key)
    }

    public func graphSeconds(
        until mark: String, after event: String, on key: ReferenceKey
    ) -> Float? {
        game.actorGraphs.seconds(until: mark, after: event, on: key)
    }

    public func actorGraphHandled(_ event: String, on key: ReferenceKey) -> Bool? {
        guard key != .player else {
            return game.gameSession?.locomotion.graph?.handledEvent(named: event) ?? false
        }
        return game.actorGraphs.handled(event, on: key)
    }

    public func writeActorGraphVariable(
        _ value: BehaviorVariableValue, named name: String, on key: ReferenceKey
    ) {
        game.actorGraphs.setVariable(value, named: name, on: key)
    }

    public func recordHealthHit(_ hit: CombatHitRecord, on key: ReferenceKey) {
        game.ragdoll.noteHit(hit, on: key)
    }

    /// A playback failure is logged by the engine and leaves the hit silent. The
    /// file loads off the main actor and is kept, so a repeated impact does not read it.
    public func playImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        playImpact(impact, at: position, gain: 1)
    }

    public func playImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>, gain: Float) {
        ImpactPlayback(owner: self).playImpact(impact, at: position, gain: gain)
    }

    public func playSound(_ sound: FormID, at position: SIMD3<Float>) {
        ImpactPlayback(owner: self).playSound(sound, at: position, gain: 1)
    }

    public func sweep(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        PlacementCalls(owner: self).sweep(query)
    }

    public func sweep(_ query: ShapeSweepQuery, meeting layers: Set<UInt8>?) -> ShapeSweepHit? {
        firstWorldHit(query) { layer in
            guard let layers, let layer else { return true }
            return layers.contains(layer)
        }
    }

    /// The first hit on the land or on a shape whose layer `meets` accepts. A hit on the land
    /// takes the material under that point.
    func firstWorldHit(_ query: ShapeSweepQuery, meets: (UInt8?) -> Bool) -> ShapeSweepHit? {
        let streamer = game.streamer
        let solid = ShapeSweeper.firstHit(
            query: query,
            shapes: streamer.collisionCandidates(overlapping: query.bounds)
                .filter { meets($0.layer) }
        )
        var land = ShapeSweeper.firstHit(
            query: query, shapes: streamer.terrainCollisionCandidates(overlapping: query.bounds)
        )
        if let point = land?.position {
            land?.material = streamer.sampleTerrain(at: SIMD2(point.x, point.y))?.material
        }
        guard let solid, let land else { return solid ?? land }
        return land.distance < solid.distance ? land : solid
    }

    public func throwSpawned(_ key: ReferenceKey, velocity: SIMD3<Float>) -> ThrownArrowState {
        guard let body = game.streamer.dynamicBodies.body(for: key) else {
            return game.streamer.referenceEntry(key: key) == nil ? .waiting : .bodiless
        }
        game.streamer.dynamicBodies.applyImpulse(
            velocity * body.definition.mass, at: body.position, to: key
        )
        return .thrown
    }

    public func groundHit(
        from point: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> TerrainRayHit? {
        SessionReads(owner: self).groundHit(from: point, along: direction, within: reach)
    }

    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        game.streamer.cellLocation(of: key)
    }

    public func residentCells() -> Set<CellSceneLocation> {
        let streamer = game.streamer
        if let interior = streamer.interiorScene?.location {
            return [interior]
        }
        return Set(streamer.composition.cells.values.compactMap(\.location))
    }

    public func spawn(
        _ reference: ReferenceSpawnState,
        in location: CellSceneLocation, isLoose: Bool
    ) -> ReferenceKey? {
        PlacementCalls(owner: self).spawn(reference, in: location, isLoose: isLoose)
    }

    /// Dropping the whole delta, as `WorldItemRuntime.removeFromWorld` does,
    /// leaves nothing of a spawned object in the next save.
    public var bodyTransients: CombatTransientCounts {
        CombatTransientCounts(
            activeRagdolls: game.ragdoll.runtime?.world.ragdollCount ?? 0,
            awakeBodies: game.streamer.dynamicBodies.activeBodyCount
        )
    }

    public func trimBodyTransients(to limits: CombatTransientLimits) -> CombatTransientCounts {
        CombatTransientCounts(
            activeRagdolls: game.ragdoll.runtime?.trim(to: limits.activeRagdolls) ?? 0,
            awakeBodies: game.streamer.dynamicBodies.sleepExcessBodies(over: limits.awakeBodies)
        )
    }
}

extension CombatMotionAdapter {
    /// Plays the impact effects of a hit.
    struct ImpactPlayback {
        let owner: CombatMotionAdapter

        func playImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>, gain: Float) {
            let impactEffects = owner.impactEffects
            impactEffects.showImpact(impact, at: position)
            guard impactEffects.isInReach(impact, at: position) else { return }
            playSound(impact.sound, at: position, gain: gain)
        }

        func playSound(_ id: FormID, at position: SIMD3<Float>, gain: Float) {
            let game = owner.game
            guard
                let engine = game.gameSession?.worldAudio, engine.isRunning,
                let assets = game.audio.assets,
                let sounds = game.combatRecords?.soundStore,
                let sound = attempt({ try sounds.resolveAny(id) }),
                let play = engine.nextPlay(of: sound)
            else { return }
            var request = AudioPlayRequest(
                name: play.path, category: sound.audioCategory ?? .footsteps,
                worldPosition: position,
                gain: gain, soundCategory: sound.descriptor.category
            )
            request.apply(play)
            assets.request(play.path, rank: play.loadRank) { [request] result in
                _ = attempt { try engine.playPositional(asset: result.get(), request: request) }
            }
        }
    }
}

extension CombatMotionAdapter {
    /// The running package's `CNAM`, which overrides the actor's own combat style.
    public func packageCombatStyle(of key: ReferenceKey) -> FormID? {
        SessionReads(owner: self).packageCombatStyle(of: key)
    }
}

extension CombatMotionAdapter: CombatActorMotion {
    public func lookActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
        // A target that leaves goes with the hold every cleared slot has.
        guard let target, seconds == nil else {
            return game.headTracking.clearLook(.exact, for: key)
        }
        game.headTracking.setLook(target, in: .exact, for: key)
    }
}

extension CombatMotionAdapter {
    /// Turns a fighter, sweeps a shape through the static world, and spawns a reference.
    struct PlacementCalls {
        let owner: CombatMotionAdapter

        func faceActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
            let game = owner.game
            // A look with pathing wins over the enemy (docs/skyrim/animation/body-turn.md).
            guard !game.headTracking.holdsBody(key) else { return }
            let race = game.effectsWorld.race(of: key)?.details.properties?.aimAngleTolerance
            _ = game.streamer.faceActor(
                key, towards: point,
                toleranceDegrees: CombatAimTolerance.degrees(raceAimAngle: race)
            )
        }

        func sweep(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
            let streamer = owner.game.streamer
            return ShapeSweeper.firstHit(
                query: query,
                shapes: streamer.staticCollisionCandidates(overlapping: query.bounds)
            )
        }

        func spawn(
            _ reference: ReferenceSpawnState, in location: CellSceneLocation, isLoose: Bool
        ) -> ReferenceKey? {
            let worldState = owner.game.worldState
            let key = worldState.allocateGeneratedKey()
            var reference = reference
            reference.worldspace = owner.game.streamer.residentWorldspace
            worldState.set(reference, for: key, in: location)
            // The AMMO model carries a movable body. A stuck arrow stays where it hit, so
            // physics must not drop it out of the wall.
            if !isLoose {
                worldState.set(ReferenceMotionType.keyframed, for: key, in: location)
            }
            return key
        }
    }

    /// Where a ray meets the land, and the combat style of an actor's package.
    struct SessionReads {
        let owner: CombatMotionAdapter
    }
}

extension CombatMotionAdapter.SessionReads {
    func groundHit(
        from point: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> TerrainRayHit? {
        let collision = owner.game.streamer.collision
        return TerrainRayMarch.firstHit(from: point, along: direction, within: reach) {
            collision.sampleTerrain(at: $0)
        }
    }

    /// The running package's `CNAM`, which overrides the actor's own combat style.
    func packageCombatStyle(of key: ReferenceKey) -> FormID? {
        owner.game.packages.runtime?.currentPackage(for: key)?.package.details.combatStyle
    }
}
