import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MagicHeldMagicAdapter` reads from the session.
@MainActor
public protocol MagicHeldMagicHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `MagicWorldAdapter`, over its own narrow host.
public struct MagicHeldMagicAdapter {
    public let game: any MagicHeldMagicHost
    public let state: MagicPartState
    public let summonedActors: MagicSummonedActorsAdapter
    public let spellDelivery: MagicSpellDeliveryAdapter
}

extension MagicHeldMagicAdapter {
    public func commandActor(_ actor: ReferenceKey, for caster: ReferenceKey) {
        summonedActors.enlist(actor, for: caster)
    }

    public func livingActors(near key: ReferenceKey, radius: Float) -> [ReferenceKey] {
        guides.livingActors(near: key, radius: radius)
    }

    public var playerRace: FormID? {
        game.menuWorld.race(of: .player)
    }

    public func aliasSpells(of key: ReferenceKey) -> Set<ReferenceKey> {
        game.scripts.bridge?.questRuntime?.aliasResolution().aliasSpells(of: key) ?? []
    }

    public func changeRace(of key: ReferenceKey, to race: FormID) -> Bool {
        game.menuWorld.setRace(of: key, to: race)
    }

    public func markEaten(_ key: ReferenceKey) {
        MagicLights(owner: self).markEaten(key)
    }

    public func aimRay(of key: ReferenceKey) -> MagicAimRay? {
        if key == .player {
            guard let gameSession = game.gameSession else { return nil }
            return MagicAimRay(
                origin: gameSession.freeFlyCamera.position,
                direction: simd_normalize(gameSession.freeFlyCamera.forward)
            )
        }
        guard let eye = spellDelivery.actorCastOrigin(of: key) else { return nil }
        let toward = spellDelivery.castTarget(of: key) - eye
        guard simd_length(toward) > 0 else { return nil }
        return MagicAimRay(origin: eye, direction: simd_normalize(toward))
    }

    /// The nearest loose body on the clutter or weapon layer whose bounding sphere the aim
    /// ray passes through, but no container (docs/skyrim/physics/grab.md#starting-a-grab).
    public func telekinesisTarget(for caster: ReferenceKey, within reach: Float) -> ReferenceKey? {
        guard let ray = aimRay(of: caster) else { return nil }
        let bodies = game.streamer.dynamicBodies.referenceBodies
        let hits = bodies.compactMap { body -> (key: ReferenceKey, along: Float)? in
            let along = simd_dot(body.position - ray.origin, ray.direction)
            guard along > 0, along <= reach, canFloat(body) else { return nil }
            let miss = simd_distance(ray.origin + ray.direction * along, body.position)
            return miss <= body.definition.boundingRadius ? (body.key, along) : nil
        }
        return hits.min { $0.along < $1.along }?.key
    }

    private func canFloat(_ body: DynamicBody) -> Bool {
        let layers = [DynamicBodyDefinition.clutterLayer, DynamicBodyDefinition.weaponLayer]
        guard layers.contains(body.definition.collisionLayer) else { return false }
        let base = game.streamer.referenceEntry(key: body.key)?.placedReference?.base
        return base.flatMap { game.inventory.itemDefinitions?.container($0) } == nil
    }

    public func heldBody(_ key: ReferenceKey) -> MagicHeldBody? {
        guard let body = game.streamer.dynamicBodies.body(for: key) else { return nil }
        return MagicHeldBody(
            position: body.position, velocity: body.linearVelocity, mass: body.definition.mass
        )
    }

    public func pushBody(_ key: ReferenceKey, impulse: SIMD3<Float>) {
        guard let body = game.streamer.dynamicBodies.body(for: key) else { return }
        game.streamer.dynamicBodies.applyImpulse(impulse, at: body.position, to: key)
    }

    public func markThrownByPlayer(_ key: ReferenceKey) {
        game.combat.impulses?.markThrownByPlayer(key)
    }

    /// An NPC is held through the ridden-actor hold, which steers its pose each frame.
    /// The player is not lifted; the grab paralyses them instead.
    public func holdActor(_ actor: ReferenceKey, at point: SIMD3<Float>?) {
        let streamer = game.streamer
        guard actor != .player else { return }
        guard let point else {
            if let ground = feet(of: actor).map({ SIMD3($0.x, $0.y, groundHeight(near: actor)) }) {
                streamer.steerRiddenActor(actor, to: ground, yaw: 0)
            }
            streamer.releaseRiddenActor(actor)
            state.grabbedActors.remove(actor)
            return
        }
        if !state.grabbedActors.contains(actor) {
            guard streamer.takeRiddenActor(actor) != nil else { return }
            state.grabbedActors.insert(actor)
        }
        streamer.steerRiddenActor(actor, to: point, yaw: 0)
    }

    /// The player is knocked back; an NPC is knocked down along the throw.
    public func throwActor(_ actor: ReferenceKey, along direction: SIMD3<Float>, force: Float) {
        let flat = SIMD3(direction.x, direction.y, 0)
        guard simd_length(flat) > 0 else { return }
        guard actor == .player else {
            guard let feet = feet(of: actor) else { return }
            _ = game.effectsWorld.knockDown(
                actor, from: feet - simd_normalize(flat) * 100, magnitude: force
            )
            return
        }
        game.gameSession?.knockPlayer(
            simd_normalize(flat) * force * Self.throwSpeedPerForce
        )
    }

    /// `fMagicGrabActorThrowForce` to speed, units per second. [WARNING] Not confirmed;
    /// the same scale `PushActorAway` uses.
    public static let throwSpeedPerForce: Float = 100

    /// The player's nearest tracked quest target, reached over the navmesh.
    public func guidePath(for caster: ReferenceKey) -> MagicGuidePath {
        guides.guidePath(for: caster)
    }

    /// Detect Life's `EFSH` on a painted actor, until the paint ends.
    func paintActor(_ actor: ReferenceKey, shader: FormID, plugin: String, shown: Bool) {
        let effects = game.effectsWorld.effects
        guard let key = effects.records.resolve(shader, fromPlugin: plugin) else { return }
        if shown {
            effects.attach(key, to: .actor(actor), cause: .spellHit, duration: nil)
        } else {
            effects.detach(key, from: .actor(actor))
        }
    }

    /// A readied enchanted weapon's look. Its enchant shader's flag bit 24 picks the weapon's
    /// blood shape over the whole weapon; the `RFCT` that replaces both is shown whole.
    func showWeaponEnchant(_ visual: WeaponEnchantVisual, on actor: ReferenceKey, shown: Bool) {
        let effects = game.effectsWorld.effects
        let records = effects.records
        let links = [
            records.resolve(visual.shader, fromPlugin: visual.plugin),
            records.resolve(visual.art, fromPlugin: visual.plugin),
            records.resolve(visual.visuals, fromPlugin: visual.plugin)
        ].compactMap(\.self)
        let hold: WeaponHold = visual.isOffHand ? .offHand : visual.isBow ? .bow : .rightHand
        for key in links {
            if shown {
                effects.attach(
                    key,
                    to: .weapon(actor, hold: hold),
                    cause: .enchantment,
                    duration: nil
                )
            } else {
                effects.detach(key, from: .weapon(actor, hold: hold))
            }
        }
    }

    /// Hands the renderer this frame's spell lights: a self-cast light floats beside its
    /// actor, an aimed one stays where it landed. A casting light floats at the same
    /// place while its caster readies the spell. Projectile and flash lights follow.
    func publishMagicLights() {
        MagicLights(owner: self).publish()
    }

    /// The hand's magic node, or in front of the eye when the actor has no posed bones.
    func castingLightPosition(_ slot: CastingLightSlot) -> SIMD3<Float>? {
        if let node = game.effectsWorld.effectBones(of: slot.caster)[slot.hand.magicNode] {
            return SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
        }
        return handLightPosition(of: slot.caster)
    }

    func handLightPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        guard let ray = aimRay(of: key) else { return nil }
        return MagicHoldCore.lightPosition(
            eye: ray.origin, forward: ray.direction, settings: game.magic.holdSettings
        )
    }

    /// Shows or drops the `MGEF` casting light of one caster's hand, written in `plugin`.
    func showCastingLight(
        _ light: FormID, plugin: String, slot: CastingLightSlot, shown: Bool
    ) {
        guard shown else {
            state.castingLights[slot] = nil
            return
        }
        state.castingLights[slot] = game.effectsWorld.effects.records.resolve(
            light,
            fromPlugin: plugin
        )
    }

    private func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        guides.feet(of: key)
    }

    /// A let-go actor lands at the height of the caster's ground: the player's feet.
    private func groundHeight(near _: ReferenceKey) -> Float {
        game.gameSession?.walkController.feetPosition.z ?? 0
    }

    /// Hands the renderer how far each dismissed summon has faded, by its reference.
    func publishSummonFades() {
        guard let gameSession = game.gameSession else { return }
        let fades = game.magic.summonFades
        guard !fades.isEmpty || !gameSession.instancePoses.fades.isEmpty else { return }
        gameSession.instancePoses.fades = fades.reduce(into: [:]) { byFormID, entry in
            guard let formID = game.streamer.referenceEntry(key: entry.key)?.formID else { return }
            byFormID[formID.rawValue] = entry.value
        }
    }
}

extension MagicHeldMagicAdapter {
    var guides: MagicGuideReadout {
        MagicGuideReadout(game: game)
    }
}

struct MagicGuideReadout {
    let game: any MagicHeldMagicHost

    /// The player's nearest tracked quest target, reached over the navmesh.
    func guidePath(for caster: ReferenceKey) -> MagicGuidePath {
        guard caster == .player, let start = feet(of: .player) else { return .noMarker }
        let targets = game.mapWorld.questTargets.map(\.position)
        guard let target = targets.min(by: { simd_distance($0, start) < simd_distance($1, start) })
        else { return .noMarker }
        let query = NavigationPathQuery(
            start: start, target: target, capsuleRadius: PlayerCapsule.standard.radius
        )
        guard case let .path(path) = game.streamer.findPath(query) else {
            return .noPath
        }
        return .path([start] + path.waypoints + [target])
    }

    func livingActors(near key: ReferenceKey, radius: Float) -> [ReferenceKey] {
        guard let center = feet(of: key) else { return [] }
        let player = [MeleeTarget(key: .player, feet: game.combat.meleeAttacker.feet)]
        let others = game.actorWorld.combatActors().filter { !$0.isDead }
            .map { MeleeTarget(key: $0.key, feet: $0.feet) }
        return (player + others)
            .filter { $0.key != key && simd_distance($0.feet, center) <= radius }
            .map(\.key)
    }

    func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        guard key != .player else { return game.gameSession?.walkController.feetPosition }
        return game.streamer.npcTransform(for: key)?.position
            ?? game.scripts.bridge?.referenceState(for: key)?.transform.position
    }
}

extension MagicHeldMagicAdapter {
    /// The spell lights the renderer draws, and the eaten mark a feeding leaves.
    struct MagicLights {
        let owner: MagicHeldMagicAdapter

        func publish() {
            let game = owner.game
            guard let renderer = game.renderer else { return }
            let effects = game.effectsWorld
            let spells = game.magic.magicLights.compactMap { light -> RenderPointLight? in
                let position: SIMD3<Float>? = switch light.anchor {
                case let .point(point): point
                case let .actor(key): owner.handLightPosition(of: key)
                }
                return position.flatMap { effects.renderLight(light.light, at: $0, strength: 1) }
            }
            let casting = owner.state.castingLights.keys.sorted {
                ("\($0.caster)", $0.hand.rawValue) < ("\($1.caster)", $1.hand.rawValue)
            }.compactMap { slot in
                owner.state.castingLights[slot].flatMap { light in
                    owner.castingLightPosition(slot).flatMap {
                        effects.renderLight(light, at: $0, strength: 1)
                    }
                }
            }
            renderer.transientPointLights = spells + casting + effects.projectileAndFlashLights()
        }

        func markEaten(_ key: ReferenceKey) {
            owner.game.scripts.bridge?.updateScriptedState(of: key) {
                $0.setFlag(ScriptedStateName.eaten, true)
            }
        }
    }
}
