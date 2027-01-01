import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagic
public import OpenSkyMagicInterface
public import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyTerrain
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MagicSpellDeliveryAdapter` reads from the session.
@MainActor
public protocol MagicSpellDeliveryHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var combat: any CombatPort { get }
    var effects: any EffectsPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldRecords: (any WorldRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `MagicWorldAdapter`, over its own narrow host.
public struct MagicSpellDeliveryAdapter {
    public let game: any MagicSpellDeliveryHost
}

extension MagicSpellDeliveryAdapter {
    /// Through the arrow's `ProjectileRuntime`, so a spell shares the fixed
    /// step, bounds and impact query. It leaves the payload's own caster.
    @discardableResult
    public func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        guard
            let runtime = game.combat.archery,
            let profile = launchProfile(of: payload),
            let shooter = spellShooter(of: payload, from: payload.caster)
        else { return false }
        return runtime.projectiles.fire(
            ProjectileShot.spell(profile: profile, payload: payload),
            from: aimed(shooter, casting: payload, flying: profile)
        ) != nil
    }

    /// The player casts from the camera, an NPC from its eye. Range zero
    /// bounds nothing, and the projectile ceiling applies; past it UESP says
    /// a shot "will phase through targets without doing any damage".
    public func aimedSpellTarget(
        within range: Float, for caster: ReferenceKey
    ) -> SpellAim {
        Aiming(owner: self).aimedSpellTarget(within: range, for: caster)
    }

    func handAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        handAiming.aim(within: range, of: payload, landsAtFeet: false)
    }

    /// The load-order `SNDR` of a failed cast: `MFSN`, or `SFSN` for a shout.
    public func castFailSound(shout: Bool) -> FormID? {
        let records = game.effectsWorld.effects.records
        return (shout ? records.shoutFailSound : records.magicFailSound)
            .flatMap(records.loadOrderFormID)
    }

    /// The player's casting hand. OpenSky aims along the camera from there, because the
    /// player character turns with the camera.
    func playerHand(
        feet: SIMD3<Float>, node: String = MagicCastNode.rightHand
    ) -> SIMD3<Float> {
        MagicCastNode.launch(
            bones: game.effectsWorld.effectBones(of: .player), aimsFromNode: false,
            feet: feet, height: PlayerCapsule.standard.height, node: node
        ).origin
    }

    public func spellLaunch(of payload: SpellPayload) -> SpellLaunch? {
        guard
            let profile = launchProfile(of: payload),
            let shooter = spellShooter(of: payload, from: payload.caster)
        else { return nil }
        return SpellLaunch(
            origin: shooter.origin, profile: profile,
            blastRadius: max(
                game.combat.explosions.spec(of: profile)?.radius ?? 0,
                SpellHitTargeting.widestRadius(of: payload.entries)
            )
        )
    }

    /// How far a cast of SPIT range `range` reaches in this session.
    public func castReach(within range: Float) -> Float {
        MagicCore.castReach(
            within: range,
            ceiling: game.combat.archery?.settings.visibleMoveDistance.value ?? 0
        )
    }

    /// An NPC's shot ahead of its moving target, with the noise of its combat aim. The
    /// player aims with the crosshair.
    func aimed(
        _ shooter: ProjectileShooter, casting payload: SpellPayload,
        flying profile: ProjectileProfile
    ) -> ProjectileShooter {
        Aiming(owner: self).aimed(shooter, casting: payload, flying: profile)
    }

    /// An NPC casts at whom it fights: the player, an ally, or a foe of its commander. The
    /// shot leaves the cast node; a race with `0x10000` also aims along it.
    func spellShooter(
        of payload: SpellPayload, from caster: ReferenceKey
    ) -> ProjectileShooter? {
        let node = MagicCastNode.name(hand: payload.hand, isDualCast: payload.isDualCast)
        guard caster != .player else {
            let shooter = game.combat.projectileShooter
            guard let feet = game.gameSession?.walkController.feetPosition else { return shooter }
            return shooter.launching(from: playerHand(feet: feet, node: node))
        }
        guard let eye = actorCastOrigin(of: caster) else { return nil }
        let scale = game.streamer.referenceEntry(key: caster)?.placedActor?.scale ?? 1
        let launch = MagicCastNode.launch(
            bones: game.effectsWorld.effectBones(of: caster),
            aimsFromNode: game.effectsWorld.race(of: caster)?.flags
                .contains(.aimsFromMagicNode) == true,
            feet: eye - SIMD3(0, 0, PlayerCapsule.standard.eyeHeight * scale),
            height: PlayerCapsule.standard.height * scale, node: node
        )
        let origin = launch.origin
        return ProjectileShooter(
            key: caster,
            origin: origin,
            aim: launch.direction
                ?? ProjectileFlight.normalized(castTarget(of: caster) - origin),
            isFirstPerson: false,
            location: game.streamer.cellLocation(of: caster)
        )
    }

    /// An NPC's eye, scaled with the actor.
    public func actorCastOrigin(of key: ReferenceKey) -> SIMD3<Float>? {
        Aiming(owner: self).actorCastOrigin(of: key)
    }

    /// Where an NPC aims: at the target of its package's shout, else at a body point of its
    /// combat target, else of the player. See
    /// docs/skyrim/ai/body-points.md#the-aim-point-of-an-npc.
    public func castTarget(of caster: ReferenceKey) -> SIMD3<Float> {
        castTarget(of: caster, aimsLow: false)
    }

    /// As above, at the lower body point for a large blast. The middle of the capsule stands
    /// in for a target without body points.
    func castTarget(of caster: ReferenceKey, aimsLow: Bool) -> SIMD3<Float> {
        if
            let key = game.magic.shoutVoice.packageShoutTarget(of: caster),
            let point = game.aiWorld.shoutAimPoint(of: key)
        {
            return point
        }
        if
            let corpse = game.combat.loop?.corpseToRaise(by: caster),
            let point = game.aiWorld.combatAimPoint(at: corpse, by: caster, aimsLow: aimsLow)
        {
            return point
        }
        if
            let key = game.combat.loop?.combatTarget(of: caster), key != .player,
            let target = game.combat.combatActor(key: key)
        {
            return game.aiWorld.combatAimPoint(at: key, by: caster, aimsLow: aimsLow)
                ?? target.feet + SIMD3(0, 0, target.capsule.centreHeight)
        }
        let player = game.combat.meleeAttacker
        return game.aiWorld.combatAimPoint(at: .player, by: caster, aimsLow: aimsLow)
            ?? player.feet + SIMD3(0, 0, player.capsule.centreHeight)
    }

    public func keyword(editorID: String) -> ReferenceKey? {
        game.worldRecords?.locationKeywords?.keyword(editorID: editorID)
            .map { ReferenceKey(resolved: $0.id) }
    }

    public func actor(_ target: ReferenceKey, faces source: ReferenceKey) -> Bool {
        MagicSightChecks(game: game).actor(target, faces: source)
    }

    public func point(_ point: SIMD3<Float>, canSee target: ReferenceKey) -> Bool {
        MagicSightChecks(game: game).point(point, canSee: target)
    }

    public func runeTriggers(for caster: ReferenceKey) -> [MeleeTarget] {
        MagicRuneReads(game: game).runeTriggers(for: caster)
    }

    public func spellHitCandidates() -> [MeleeTarget] {
        MagicRuneReads(game: game).spellHitCandidates()
    }

    var runeReads: MagicRuneReads {
        MagicRuneReads(game: game)
    }

    func launchProfile(of payload: SpellPayload) -> ProjectileProfile? {
        MagicRuneReads(game: game).launchProfile(of: payload)
    }

    public func navmeshPoint(near point: SIMD3<Float>, within radius: Float) -> SIMD3<Float>? {
        game.streamer.navmeshSpots(near: point, within: radius, largeActor: false).first
    }

    func detonateRune(_ payload: SpellPayload, at position: SIMD3<Float>) {
        MagicRuneReads(game: game).detonateRune(payload, at: position)
    }

    var isOutdoors: Bool {
        !game.streamer.isInterior
    }
}

private struct StandingActor {
    let feet: SIMD3<Float>
    let facing: Float
    let height: Float
}

/// Whether a ward faces its source, and whether a point sees an actor past the walls.
struct MagicSightChecks {
    let game: any MagicSpellDeliveryHost

    /// How far the wall ray starts from the impact, so the surface a projectile hit
    /// does not count as the wall.
    static let sightStartOffset: Float = 2

    func actor(_ target: ReferenceKey, faces source: ReferenceKey) -> Bool {
        guard let holder = standing(target), let caster = standing(source) else { return true }
        return WardArc.covers(
            holder: SIMD2(holder.feet.x, holder.feet.y), facing: holder.facing,
            source: SIMD2(caster.feet.x, caster.feet.y)
        )
    }

    func point(_ point: SIMD3<Float>, canSee target: ReferenceKey) -> Bool {
        guard let actor = standing(target) else { return true }
        let centre = actor.feet + SIMD3(0, 0, PlayerCapsule.centreHeight(height: actor.height))
        let path = centre - point
        let distance = simd_length(path)
        guard distance > Self.sightStartOffset else { return true }
        let direction = path / distance
        let hit = game.combat.sweepProjectile(.sphere(
            center: point + direction * Self.sightStartOffset,
            radius: 0,
            direction: direction,
            maximumDistance: distance - Self.sightStartOffset
        ))
        return hit == nil
    }

    private func standing(_ key: ReferenceKey) -> StandingActor? {
        if key == .player {
            let player = game.combat.meleeAttacker
            return StandingActor(
                feet: player.feet, facing: player.facing, height: player.capsule.height
            )
        }
        guard let actor = game.actorWorld.combatActors().first(where: { $0.key == key })
        else { return nil }
        return StandingActor(
            feet: actor.feet, facing: actor.yaw, height: actor.capsule.height * actor.scale
        )
    }
}

/// The targets a rune or a spell hit can strike, and the rune's explosion.
struct MagicRuneReads {
    let game: any MagicSpellDeliveryHost

    /// The living actors that are neutral or hostile to `caster`, without ghosts and those
    /// `caster` commands (docs/skyrim/magic/runes.md#who-sets-it-off).
    func runeTriggers(for caster: ReferenceKey) -> [MeleeTarget] {
        let living = Set(game.actorWorld.combatActors().filter { !$0.isDead }.map(\.key))
        let commanders = game.combat.loop?.commanders ?? [:]
        return spellHitCandidates().filter { target in
            let key = target.key
            return key != caster && (key == .player || living.contains(key))
                && commanders[key] != caster && !isGhost(key) && !isFriend(key, of: caster)
        }
    }

    private func isFriend(_ actor: ReferenceKey, of caster: ReferenceKey) -> Bool {
        switch game.factions.reaction(of: actor, toward: caster) {
        case .ally, .friend: true
        case .neutral, .enemy, nil: false
        }
    }

    func isGhost(_ actor: ReferenceKey) -> Bool {
        game.scripts.bridge?.actorFlags(of: actor)?.contains(.ghost) ?? false
    }

    func cell(at position: SIMD3<Float>) -> CellSceneLocation? {
        if let interior = game.streamer.interiorScene {
            return interior.location
        }
        let coordinate = CellGridManager.cellCoordinate(for: position)
        return game.streamer.composition.cells[coordinate]?.location
    }

    func isLoaded(_ cell: CellSceneLocation) -> Bool {
        game.streamer.residentCellLocations.contains(cell)
    }

    func spellHitCandidates() -> [MeleeTarget] {
        game.combat.projectileTargets().filter { $0.key != .player } + [playerTarget]
    }

    private var playerTarget: MeleeTarget {
        MeleeTarget(key: .player, feet: game.combat.meleeAttacker.feet)
    }

    func body(of payload: SpellPayload) -> RuneBody {
        guard let profile = launchProfile(of: payload) else { return .none }
        return RuneBody(
            proximity: profile.explosionProximity, collisionRadius: profile.collisionRadius,
            explosionRadius: game.combat.explosions.spec(of: profile)?.radius ?? 0
        )
    }

    /// The `PROJ` profile a cast launches, with a dual cast's art and sizes.
    func launchProfile(of payload: SpellPayload) -> ProjectileProfile? {
        guard
            let link = payload.launchedProjectile,
            var profile = game.combat.items?.projectileProfile(link)
        else { return nil }
        if let dual = payload.dualCastExplosion {
            profile.explosion = dual
        } else if case let .effect(link, plugin) = payload.explosion.source {
            profile.explosion = nil
            profile.explosionRecord = game.effects.records.resolve(link, fromPlugin: plugin)
        }
        profile.explosionRadius = payload.explosion.area
            .map(MagicAreaSettings.documentedDefaults.radius)
        profile.isExplosionHostile = payload.explosion.isHostile
        profile.visuals.scale = payload.projectileScale
        profile.explosionScale = payload.explosionScale
        return profile
    }

    /// The rune's `PROJ` explosion, as a spell projectile's impact sets it off.
    func detonateRune(_ payload: SpellPayload, at position: SIMD3<Float>) {
        let explosions = game.combat.explosions
        guard
            let profile = launchProfile(of: payload),
            let spec = explosions.spec(of: profile)
        else { return }
        explosions.detonate(
            spec, at: position, cause: .spell, origin: ExplosionOrigin(shooter: payload.caster)
        )
    }
}

extension MagicSpellDeliveryAdapter {
    /// Where a cast leaves an actor's hand and what the aimed spell hits.
    struct Aiming {
        let owner: MagicSpellDeliveryAdapter
    }
}

extension MagicSpellDeliveryAdapter.Aiming {
    /// An NPC's eye, scaled with the actor.
    func actorCastOrigin(of key: ReferenceKey) -> SIMD3<Float>? {
        let streamer = owner.game.streamer
        guard
            let actor = streamer.referenceEntry(key: key)?.placedActor
        else { return nil }
        let moved = streamer.npcTransform(for: key)
            ?? owner.game.worldState.component(ReferenceTransformOverride.self, for: key)
        let feet = moved?.position ?? actor.placement.position
        return feet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight * actor.scale)
    }

    /// The player casts from the camera, an NPC from its eye. Range zero
    /// bounds nothing, and the projectile ceiling applies; past it UESP says
    /// a shot "will phase through targets without doing any damage".
    func aimedSpellTarget(
        within range: Float, for caster: ReferenceKey
    ) -> SpellAim {
        let reach = owner.castReach(within: range)
        let origin: SIMD3<Float>
        let direction: SIMD3<Float>
        if caster == .player {
            guard let gameSession = owner.game.gameSession else { return .none }
            origin = gameSession.freeFlyCamera.position
            direction = ProjectileFlight.normalized(gameSession.freeFlyCamera.forward)
        } else {
            guard let eye = actorCastOrigin(of: caster) else { return .none }
            origin = eye
            direction = ProjectileFlight.normalized(owner.castTarget(of: caster) - eye)
        }
        return ray(
            from: origin, reaching: direction * reach, by: caster, landsAtFeet: false
        )
    }

    /// What a ray from `origin` over `way` reaches; a location cast lands at a hit actor's
    /// feet.
    func ray(
        from origin: SIMD3<Float>, reaching way: SIMD3<Float>, by caster: ReferenceKey,
        landsAtFeet: Bool
    ) -> SpellAim {
        let combat = owner.game.combat
        let candidates = combat.projectileTargets()
        let impact = ProjectileImpactQuery.first(
            step: ProjectileStep(from: origin, to: origin + way, radius: 0),
            targets: candidates,
            shooter: caster,
            sweep: { combat.sweepProjectile($0) }
        )
        var aim = SpellAim(
            target: impact?.target,
            position: impact.map { hit in
                let actor = landsAtFeet ? hit.target : nil
                return actor.flatMap { key in candidates.first { $0.key == key }?.feet }
                    ?? hit.position
            } ?? origin + way,
            candidates: candidates
        )
        aim.hitSomething = impact != nil
        aim.impactPoint = impact?.position
        aim.hitFixedSurface = impact.map { hit in
            hit.target == nil && hit.layer.map(SpellAim.fixedLayers.contains) ?? true
        } ?? false
        return aim
    }

    func aimed(
        _ shooter: ProjectileShooter, casting payload: SpellPayload,
        flying profile: ProjectileProfile
    ) -> ProjectileShooter {
        guard
            shooter.key != .player, let projectiles = owner.game.combat.archery?.projectiles,
            owner.game.effectsWorld.race(of: shooter.key)?.flags
                .contains(.aimsFromMagicNode) != true
        else { return shooter }
        let blast = owner.game.combat.explosions.spec(of: profile)
        let isLarge = owner.game.combat.archery?.settings.aimsLow(
            explosionRadius: blast?.radius ?? 0,
            spellArea: payload.entries.map(\.area).max() ?? 0
        ) ?? false
        let aimsLow = isLarge && owner.game.combat.loop?
            .castAimsNormally(by: shooter.key) != true
        let shoutTarget = owner.game.magic.shoutVoice.packageShoutTarget(of: shooter.key)
        let loop = owner.game.combat.loop
        let target = shoutTarget ?? loop?.corpseToRaise(by: shooter.key)
            ?? loop?.combatTarget(of: shooter.key) ?? .player
        var spellAim = NPCSpellAim(
            origin: shooter.origin,
            point: owner.castTarget(of: shooter.key, aimsLow: aimsLow),
            velocity: loop?.targetVelocity(of: target) ?? .zero,
            profile: profile, isNoisy: !payload.isConcentration && shoutTarget == nil
        )
        if spellAim.isNoisy, !aimsLow {
            spellAim.drifts = owner.game.aiWorld.combatAimDrifts(at: target, by: shooter.key)
        }
        if shoutTarget == nil {
            spellAim.aimPoint = loop?.castAimPoint(of: spellAim, at: target, by: shooter.key)
        }
        guard let direction = projectiles.npcSpellAim(spellAim) else { return shooter }
        return ProjectileShooter(
            key: shooter.key, origin: shooter.origin, aim: direction,
            isFirstPerson: false, location: shooter.location
        )
    }
}
