import Foundation
import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// What `EffectsTrapControlAdapter` reads from the session.
@MainActor
public protocol EffectsTrapControlHost: AnyObject, SendableMetatype {
    var effects: any EffectsPort { get }
    var combat: any CombatPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hazardWorld: any HazardWorldPort { get }
    var hazards: any HazardPort { get }
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
    var objectAnimationWorld: any ObjectAnimationWorldPort { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
public struct EffectsTrapControlAdapter {
    public let game: any EffectsTrapControlHost
    public let state: EffectsPartState
    public let bodyImpulses: EffectsBodyImpulsesAdapter
    public let locator: EffectsLocatorAdapter
}

extension EffectsTrapControlAdapter {
    /// The cell rebuild that the write starts makes the collision simulate or hold.
    /// A body made to hold keeps the pose it has now, not its last resting one.
    public func setMotionType(
        _ motionType: ReferenceMotionType,
        of reference: ReferenceKey
    ) -> Bool {
        guard let cell = game.streamer.cellLocation(of: reference) else { return false }
        if motionType != .dynamic, let body = game.streamer.dynamicBodies.body(for: reference) {
            let pose = PlacedReference.Placement(
                position: body.originPosition,
                rotation: MatrixMath.eulerAngles(of: body.orientation)
            )
            let current = game.scripts.bridge?.referenceState(for: reference)?.transform
            if current.map({ !Self.isSamePose(pose, as: $0.position, $0.rotation) }) ?? true {
                game.worldState.set(
                    ReferenceTransformOverride(
                        position: pose.position, rotation: pose.rotation,
                        scale: current?.scale ?? 1
                    ),
                    for: reference, in: cell
                )
            }
            game.streamer.dynamicBodies.remove(reference)
        }
        game.worldState.set(motionType, for: reference, in: cell)
        return true
    }

    /// Closer than this, in units, a body has not moved.
    private static let samePlace: Float = 0.01
    /// Closer than this, in radians, a body has not turned.
    private static let sameAngle: Float = 0.0001

    /// A body that never moved needs no transform write, which would rebuild the cell.
    private static func isSamePose(
        _ pose: PlacedReference.Placement, as position: SIMD3<Float>, _ rotation: SIMD3<Float>
    ) -> Bool {
        simd_distance(pose.position, position) < samePlace
            && simd_reduce_max(simd_abs(pose.rotation - rotation)) < sameAngle
    }

    /// Clears the moves and the motion type, or moves the object to the position of `target`.
    /// Its rotation, inventory and other state stay. An actor is not reset here.
    public func resetReference(_ reference: ReferenceKey, to target: ReferenceKey?) -> Bool {
        let streamer = game.streamer
        guard
            streamer.referenceEntry(key: reference)?.placedActor == nil
        else { return false }
        streamer.dynamicBodies.remove(reference)
        game.worldState.reset(.motionType, for: reference)
        guard
            let target,
            let destination = game.scripts.bridge?.referenceState(for: target)?.transform
        else {
            game.worldState.reset(.transform, for: reference)
            return true
        }
        let own = game.scripts.bridge?.referenceState(for: reference)?.transform
        game.worldState.set(
            Self.resetPose(own: own, target: destination),
            for: reference, in: streamer.cellLocation(of: reference)
        )
        return true
    }

    /// Only the position of the target is copied.
    static func resetPose(
        own: ReferenceTransformOverride?, target: ReferenceTransformOverride
    ) -> ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: target.position, rotation: own?.rotation ?? .zero, scale: own?.scale ?? 1
        )
    }

    public func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool {
        EffectsTrapWeapon(game: game).fireWeapon(weapon, from: source, ammunition: ammunition)
    }
}

extension EffectsTrapControlAdapter {
    @discardableResult
    public func placeLaunchedHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, launch: HazardLaunch
    ) -> Bool {
        guard let spec = game.hazardWorld.hazardSpec(for: hazard) else { return false }
        return game.hazards.spawn(HazardPlacement(
            id: state.nextHazardKey(), spec: spec, position: position, launch: launch
        ))
    }

    @discardableResult
    public func spawnLaunchedHazard(
        _ hazard: ReferenceKey, on anchor: ReferenceKey, launch: HazardLaunch
    ) -> Bool {
        guard let position = locator.trapPosition(of: anchor) else { return false }
        return placeLaunchedHazard(hazard, at: position, launch: launch)
    }

    public func placeAtMe(
        _ base: ReferenceKey,
        at anchor: ReferenceKey,
        count: Int
    ) -> ReferenceKey? {
        guard let position = locator.trapPosition(of: anchor) else { return nil }
        if let spec = game.hazardWorld.hazardSpec(for: base) {
            var last: ReferenceKey?
            for _ in 0 ..< max(1, count) {
                let key = state.nextHazardKey()
                game.hazards.spawn(HazardPlacement(id: key, spec: spec, position: position))
                last = key
            }
            return last
        }
        guard let spec = game.combat.explosions.spec(for: base) else {
            let weapon = EffectsTrapWeapon(game: game)
            guard let profile = weapon.projectile(base) else {
                return spawn(base, at: anchor, count: count)
            }
            return weapon.launch(profile, from: anchor, count: count) { state.nextHazardKey() }
        }
        let rotation = game.scripts.bridge?.referenceState(for: anchor)?.transform.rotation
        var last: ReferenceKey?
        for _ in 0 ..< max(1, count) {
            var origin = ExplosionOrigin(rotation: rotation ?? .zero)
            origin.reference = state.nextHazardKey()
            game.combat.explosions.detonate(spec, at: position, cause: .script, origin: origin)
            last = origin.reference
        }
        return last
    }

    /// How far above the actor the search for the ground starts, and how far below it ends
    /// (docs/skyrim/scripting/papyrus-activation.md).
    static let pileSearchAbove: Float = 32
    static let pileSearchBelow: Float = 256

    /// A fixed body also refuses a grab, because no simulated body answers for it.
    public func attachAshPile(
        _ base: ReferenceKey, to actor: ReferenceKey
    ) -> ReferenceKey? {
        guard
            let pile = game.scripts.bridge?.spawnReference(of: base, at: actor),
            let spawn = game.worldState.component(ReferenceSpawnState.self, for: pile)
        else { return nil }
        let feet = locator.trapPosition(of: actor) ?? spawn.placement.position
        let ground = game.streamer.collision.ashPileGround(
            from: feet + SIMD3(0, 0, Self.pileSearchAbove),
            to: feet - SIMD3(0, 0, Self.pileSearchBelow)
        )
        var lying = ReferenceSpawnState(
            base: spawn.base, location: spawn.location, worldspace: spawn.worldspace,
            placement: PlacedReference.Placement(
                position: ground?.position ?? feet,
                rotation: ground?.ashPileRotation
                    ?? SIMD3(0, 0, spawn.placement.rotation.z)
            ),
            scale: spawn.scale, count: spawn.count
        )
        lying.levelModifier = spawn.levelModifier
        game.worldState.set(lying, for: pile, in: spawn.location)
        game.worldState.set(ReferenceMotionType.fixed, for: pile, in: spawn.location)
        return pile
    }

    /// Papyrus impulses are in Havok units; the bodies simulate in game units.
    public func applyImpulse(_ impulse: SIMD3<Float>, to reference: ReferenceKey) -> Bool {
        guard let body = game.streamer.dynamicBodies.body(for: reference) else { return false }
        game.streamer.dynamicBodies.applyImpulse(
            impulse * NIFCollisionModel.havokToEngineScale, at: body.position, to: reference
        )
        return true
    }

    /// The player and an NPC slide on their capsules. The game also ragdolls an NPC
    /// that `PushActorAway` hits; OpenSky does not.
    public func pushActor(
        _ actor: ReferenceKey, awayFrom source: ReferenceKey,
        along direction: SIMD3<Float>?, speed: Float
    ) -> Bool {
        guard
            speed != 0, speed.isFinite,
            let feet = locator.trapPosition(of: actor) else { return false }
        let away = direction ?? locator.trapPosition(of: source).map { feet - $0 } ?? .zero
        let flat = SIMD3(away.x, away.y, 0)
        guard simd_length(flat) > 0 else { return false }
        return bodyImpulses.knockActor(
            actor,
            velocity: simd_normalize(flat) * speed,
            knockdown: false
        )
    }

    public func knockDownActor(
        _ actor: ReferenceKey, awayFrom source: ReferenceKey, magnitude: Float
    ) -> Bool {
        guard !isRestrained(actor), let from = locator.trapPosition(of: source) else {
            return false
        }
        return bodyImpulses.knockDown(actor, from: from, magnitude: magnitude)
    }

    /// `SetRestrained`: no push moves the actor.
    func isRestrained(_ actor: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: actor).flag(ScriptedStateName.restrained) == true
    }

    public func staggerActor(_ actor: ReferenceKey, magnitude: Float) -> Bool {
        game.magicWorld.staggerActor(actor, magnitude: magnitude)
    }

    /// An actor with a loaded body is High (docs/opensky/ai/ai-process-levels.md).
    public func isAtFullAIDetail(_ actor: ReferenceKey) -> Bool {
        actor == .player || game.streamer.residentActorEntry(key: actor) != nil
    }

    /// An actor that is getting up is hit; one that lies on the ground is not.
    public func refusesAreaStagger(_ actor: ReferenceKey) -> Bool {
        let scripted = game.scripts.bridge?.scriptedState(of: actor)
        let facts = actor == .player
            ? game.combat.playerActionFacts : game.combat.loop?.actionFacts(of: actor)
        return bodyImpulses.isOnGround(actor)
            || facts?.isStaggered == true
            || game.magic.archetypeActions.influence(of: actor).isParalysed
            || game.worldState.component(ActorDeathState.self, for: actor)?.isDead == true
            || [ScriptedStateName.unconscious, ScriptedStateName.restrained]
            .contains { scripted?.flag($0) == true }
    }

    public func incomingStagger(_ strength: Float, on actor: ReferenceKey) -> Float {
        game.magicWorld.incomingStagger(strength, on: actor)
    }

    public func createDetectionEvent(
        owner: ReferenceKey, level: Float, at position: SIMD3<Float>
    ) {
        game.perception.runtime?.noteSoundEvent(owner: owner, level: level, at: position)
    }

    /// Any other base becomes `count` spawned references, and the last one is answered.
    private func spawn(_ base: ReferenceKey, at anchor: ReferenceKey, count: Int) -> ReferenceKey? {
        guard let bridge = game.scripts.bridge else { return nil }
        var last: ReferenceKey?
        for _ in 0 ..< max(1, count) {
            last = bridge.spawnReference(of: base, at: anchor) ?? last
        }
        return last
    }
}

extension EffectsTrapControlAdapter {
    public func playEffect(
        _ effect: ReferenceKey, on target: ReferenceKey, duration: Float?, facing: ReferenceKey?
    ) -> Bool {
        game.effects.attach(
            effect, to: .actor(target), cause: .script, duration: duration, facing: facing
        ) != nil
    }

    public func stopEffect(_ effect: ReferenceKey, on target: ReferenceKey) -> Bool {
        game.effects.detach(effect, from: .actor(target)) > 0
    }

    public func applyImageSpaceModifier(
        _ modifier: ReferenceKey, strength: Float, held: Bool, fadeSeconds: Float
    ) -> Bool {
        guard let gameSession = game.gameSession else { return false }
        return game.effects.startModifier(
            modifier, strength: strength, looping: held, fadeIn: fadeSeconds,
            on: &gameSession.imageSpace
        )
    }

    public func removeImageSpaceModifier(_ modifier: ReferenceKey, fadeSeconds: Float) {
        guard let gameSession = game.gameSession else { return }
        game.effects.stopModifier(modifier, fadeOut: fadeSeconds, on: &gameSession.imageSpace)
    }
}

/// A weapon a script fires from an object, such as a trap's bow, for
/// `EffectsTrapControlAdapter`.
struct EffectsTrapWeapon {
    let game: any EffectsTrapControlHost

    /// The CK wiki "Fire - Weapon": a shot from a non-actor needs `akAmmo`, spends no
    /// ammunition, and leaves along the source's heading. Its damage is the weapon's
    /// plus the arrow's, with no skill or perk, and the weapon's enchantment applies.
    func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool {
        guard
            let items = game.combat.items, let bridge = game.scripts.bridge,
            let runtime = game.combat.archery,
            let weaponID = bridge.localFormID(of: weapon), let bow = items.weapon(weaponID),
            let ammunitionID = ammunition.flatMap(bridge.localFormID(of:)),
            let arrow = items.archeryAmmunition(ammunitionID),
            let shooter = shooter(at: source, nodes: bow.launchNodeNames)
        else { return false }
        var payload = ArrowPayload(
            damage: ArcheryDamage.resolve(
                bowDamage: Float(bow.damage), arrowDamage: arrow.damage
            ),
            weapon: weaponID,
            ammunition: arrow.item,
            enchantment: game.magic.weaponEnchantments.enchantmentProfile(of: weaponID)
        )
        payload.spendsAmmunition = false
        payload.impactDataSet = bow.impactDataSet
        let shot = ProjectileShot(profile: arrow.profile, payload: .arrow(payload))
        return runtime.projectiles.fire(shot, from: shooter) != nil
    }

    /// The profile of a `PROJ` base, or nil for a base that does not fly.
    func projectile(_ base: ReferenceKey) -> ProjectileProfile? {
        game.scripts.bridge?.localFormID(of: base)
            .flatMap { game.combat.items?.projectileProfile($0) }
    }

    /// Launches projectiles that carry nothing from the place of `anchor`, along its heading
    /// and pitch (docs/skyrim/scripting/papyrus-world.md#placing-a-projectile). Each gets a
    /// key of its own, which is its shooter too. Returns the last one.
    func launch(
        _ profile: ProjectileProfile, from anchor: ReferenceKey, count: Int,
        nextKey: () -> ReferenceKey
    ) -> ReferenceKey? {
        guard
            let runtime = game.combat.archery,
            let transform = game.scripts.bridge?.referenceState(for: anchor)?.transform
        else { return nil }
        var last: ReferenceKey?
        for _ in 0 ..< max(1, count) {
            let shooter = ProjectileShooter(
                key: nextKey(), origin: transform.position,
                aim: ExplosionObjectPlacement.direction(of: transform.rotation),
                isFirstPerson: false, location: game.streamer.cellLocation(of: anchor)
            )
            let shot = ProjectileShot(profile: profile, payload: .bare)
            guard runtime.projectiles.fire(shot, from: shooter) != nil else { return last }
            last = shooter.key
        }
        return last
    }

    /// The world position of the first of `nodes` the source's running graph has.
    func launchNode(of source: ReferenceKey, nodes: [String]) -> SIMD3<Float>? {
        guard let entry = game.streamer.referenceEntry(key: source) else { return nil }
        let objects = game.objectAnimationWorld.objects
        for node in nodes {
            if let bone = objects.worldBone(of: entry.formID.rawValue, named: node) {
                return SIMD3(bone.columns.3.x, bone.columns.3.y, bone.columns.3.z)
            }
        }
        return nil
    }

    /// The shot leaves from the source's launch node, else from its position.
    func shooter(at source: ReferenceKey, nodes: [String]) -> ProjectileShooter? {
        guard let transform = game.scripts.bridge?.referenceState(for: source)?.transform else {
            return nil
        }
        return ProjectileShooter(
            key: source,
            origin: launchNode(of: source, nodes: nodes) ?? transform.position,
            aim: ProjectileShooter.headingAim(zRotation: transform.rotation.z),
            isFirstPerson: false,
            location: game.streamer.cellLocation(of: source)
        )
    }
}
