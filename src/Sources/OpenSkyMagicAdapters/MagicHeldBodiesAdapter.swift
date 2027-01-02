// The bodies Telekinesis and Grab Actor hold in the loaded world: loose objects, and the
// ragdoll of an actor that hangs from its chest (docs/skyrim/physics/grab.md#magic-holds).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyPhysics
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MagicHeldBodiesAdapter` reads from the session.
@MainActor
public protocol MagicHeldBodiesHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var playerGrab: any PlayerGrabPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

struct MagicHeldBodiesAdapter: MagicHeldBodyWorld {
    static let chestNode = "NPC Spine2 [Spn2]"
    static let rootNode = "NPC Root [Root]"
    /// The feet pull a hanging actor upright; no other body has weight.
    static let hangingGravity = [
        "NPC L Foot [Lft ]": hangingFootGravity, "NPC R Foot [Rft ]": hangingFootGravity
    ]
    private static let hangingFootGravity: Float = 2
    /// How far around the first object a dual Telekinesis takes others.
    static let dualRadius: Float = 17.5

    let game: any MagicHeldBodiesHost

    // MARK: - Loose bodies

    /// The nearest loose body on the clutter or weapon layer whose bounding sphere the aim
    /// ray passes through, but no container (docs/skyrim/physics/grab.md#starting-a-grab),
    /// then others that overlap a small sphere around it. The spring holds the body the ray
    /// met, and the heaviest one of the others.
    func telekinesisTargets(
        along ray: MagicAimRay, within reach: Float, limit: Int
    ) -> [MagicHeldObject] {
        let loose = game.streamer.dynamicBodies
        let bodies = loose.referenceBodies.filter(canFloat)
        let hits = bodies.compactMap { body -> (body: DynamicBody, along: Float)? in
            let along = simd_dot(body.position - ray.origin, ray.direction)
            guard along > 0, along <= reach else { return nil }
            let miss = simd_distance(ray.origin + ray.direction * along, body.position)
            return miss <= body.definition.boundingRadius ? (body, along) : nil
        }
        guard limit > 0, let first = hits.min(by: { $0.along < $1.along })?.body else { return [] }
        let others = Set(bodies.filter { body in
            body.key != first.key && simd_distance(body.position, first.position)
                <= Self.dualRadius + body.definition.boundingRadius
        }.map(\.key)).sorted().prefix(limit - 1)
        return [MagicHeldObject(first.key, part: first.part?.index)] + others.map { key in
            MagicHeldObject(key, part: loose.bodyToHold(of: key, hitAt: nil)?.part?.index)
        }
    }

    private func canFloat(_ body: DynamicBody) -> Bool {
        let layers = [DynamicBodyDefinition.clutterLayer, DynamicBodyDefinition.weaponLayer]
        guard layers.contains(body.definition.collisionLayer) else { return false }
        let base = game.streamer.referenceEntry(key: body.key)?.placedReference?.base
        return base.flatMap { game.inventory.itemDefinitions?.container($0) } == nil
    }

    func heldBody(_ object: MagicHeldObject) -> MagicHeldBody? {
        let loose = game.streamer.dynamicBodies
        guard
            let body = loose.body(for: object.key, part: object.part)
            ?? hangingBody(of: object.key)?.body
        else { return nil }
        var held = MagicHeldBody(
            position: body.position, velocity: body.linearVelocity, mass: body.definition.mass,
            heaviestContact: loose.heaviestMass(touching: body)
        )
        held.isComplex = body.definition.isComplex
        if let walk = game.gameSession?.walkController {
            held.carriesPlayer = loose.carries(
                capsule: walk.capsule, feetPosition: walk.feetPosition, on: object.key,
                part: object.part
            )
        }
        return held
    }

    var playerHandHolds: Bool {
        game.playerGrab.grabReadout.held != nil
    }

    func emptyPlayerHand() {
        game.playerGrab.letGo()
    }

    func pushBody(_ object: MagicHeldObject, impulse: SIMD3<Float>) {
        guard
            let body = game.streamer.dynamicBodies.body(for: object.key, part: object.part)
        else { return }
        game.streamer.dynamicBodies.applyImpulse(impulse, at: body.position, to: object.key)
    }

    func nearestHit(
        along ray: MagicAimRay, within reach: Float, ignoring ignored: [ReferenceKey]
    ) -> Float? {
        guard
            let ray = InteractionRay(
                origin: ray.origin, direction: ray.direction, maximumDistance: reach
            )
        else { return nil }
        let bodies = game.streamer.dynamicBodies
        let own = Set(ignored.compactMap { bodies.body(for: $0)?.reference })
        return game.streamer.collision.nearestHitPastBodies(ray: ray, ignoring: own)?.distance
    }

    func telekinesisSound(throwing: Bool) -> FormID? {
        let records = game.effectsWorld.effects.records
        return (throwing ? records.telekinesisThrowSound : records.telekinesisGrabSound)
            .flatMap(records.loadOrderFormID)
    }

    func markThrownByPlayer(_ key: ReferenceKey) {
        game.combat.impulses?.markThrownByPlayer(key)
    }

    // MARK: - A hanging actor

    /// The actor falls limp from its pose with no push. One that is never knocked down is
    /// held on its feet.
    func hangActor(_ actor: ReferenceKey) -> MagicActorHang {
        guard let runtime = game.ragdoll.runtime else { return .refused }
        let isLimp = runtime.ragdollsForConstraint(actor)
        let flags = game.effectsWorld.race(of: actor)?.flags ?? []
        guard
            isLimp || flags.isDisjoint(with: [.noKnockdowns, .immobile])
            && !game.effectsWorld.isRestrained(actor)
        else { return .upright }
        let downTime = game.combat.impulses?.settings.knockdownTime
            ?? ImpulseSettings.vanilla.knockdownTime
        guard
            isLimp || game.ragdoll.collapse(actor, downTime: downTime),
            hangingBody(of: actor) != nil
        else { return .refused }
        runtime.scaleGravity(of: actor, by: 0, bones: Self.hangingGravity)
        return .limp
    }

    func steerHungActor(_ actor: ReferenceKey, velocity: SIMD3<Float>) {
        guard let index = hangingBody(of: actor)?.index else { return }
        game.ragdoll.runtime?.steerBody(index, of: actor, velocity: velocity)
    }

    /// The throw is an attack, but no hit: the actor gets no `OnHit`.
    func throwActor(_ actor: ReferenceKey, from caster: ReferenceKey, force: Float) {
        game.ragdoll.runtime?.scaleGravity(of: actor, by: 1, bones: [:])
        guard game.worldState.component(ActorDeathState.self, for: actor)?.isDead != true
        else { return }
        _ = game.effectsWorld.knockDownActor(actor, awayFrom: caster, magnitude: force)
        game.effectsWorld.noteAttack(on: actor, by: caster)
    }

    /// The chest's body, else the root's, else the heaviest.
    private func hangingBody(of actor: ReferenceKey) -> (index: Int, body: DynamicBody)? {
        guard let instance = game.ragdoll.runtime?.world.instance(for: actor) else { return nil }
        let names = instance.definition.bones.map(\.boneName)
        let index = names.firstIndex(of: Self.chestNode) ?? names.firstIndex(of: Self.rootNode)
            ?? instance.bodies.indices.max {
                instance.bodies[$0].definition.mass < instance.bodies[$1].definition.mass
            }
        guard let index, instance.bodies.indices.contains(index) else { return nil }
        return (index, instance.bodies[index])
    }
}
