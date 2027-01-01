// The physics side of a dragon's grab: where its target is held, and the joint
// (docs/skyrim/world/dragon-grab.md).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `DragonGrabBodiesAdapter` reads from the session.
@MainActor
public protocol DragonGrabBodiesHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combatWorld: any CombatWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `DragonFlightWorldAdapter`, over its own narrow host.
struct DragonGrabBodiesAdapter {
    let game: any DragonGrabBodiesHost
    /// The "fly grab" type of docs/skyrim/formats/body-parts.md.
    private static let flyGrabPart: UInt8 = 4

    /// Where the "fly grab" part of `target` is in its present pose.
    func aimPoint(of target: ReferenceKey) -> SIMD3<Float>? {
        game.combatWorld.bodyPartNode(of: target, type: Self.flyGrabPart)
            .flatMap { pose(of: $0, on: target) }
            .map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
    }

    /// Only a ragdoll or a loose body can hang. The body of a living actor follows its
    /// animation, so the joint does not pull it.
    func carry(_ target: ReferenceKey, by actor: ReferenceKey, node: String) {
        guard let point = bodyCentre(of: actor, node: node) else { return }
        let pin = PhysicsPin(
            end: heldEnd(of: target), partner: PhysicsLinkEnd(reference: actor, node: node),
            point: point
        )
        if game.actorWorld.combatActor(key: target) == nil {
            _ = game.streamer.dynamicBodies.addPin(pin)
        } else if
            let runtime = game.ragdoll.runtime, runtime.isDead(target),
            runtime.ragdollsForConstraint(target)
        {
            _ = runtime.addPin(pin)
        }
    }

    func release(_ target: ReferenceKey, by actor: ReferenceKey, node: String) {
        let ends = (heldEnd(of: target), PhysicsLinkEnd(reference: actor, node: node))
        _ = game.ragdoll.runtime?.removeConstraints(ends.0, ends.1)
        _ = game.streamer.dynamicBodies.removePins(ends.0, ends.1)
    }

    /// The centre of the body at the "fly grab" part, in that body's own space.
    private func heldEnd(of target: ReferenceKey) -> PhysicsLinkEnd {
        let node = game.combatWorld.bodyPartNode(of: target, type: Self.flyGrabPart) ?? ""
        let centre = bone(named: node, of: target)?.body.centerOfMass
        return PhysicsLinkEnd(reference: target, node: node, offset: centre ?? .zero)
    }

    /// Where the centre of the body at `node` is in the present pose, or the node without one.
    private func bodyCentre(of actor: ReferenceKey, node: String) -> SIMD3<Float>? {
        guard let pose = pose(of: node, on: actor) else { return nil }
        let centre = bone(named: node, of: actor).map {
            $0.bindBoneInverse * SIMD4($0.body.centerOfMass, 1)
        } ?? SIMD4(0, 0, 0, 1)
        let world = pose * centre
        return SIMD3(world.x, world.y, world.z)
    }

    private func pose(of node: String, on actor: ReferenceKey) -> float4x4? {
        let bones = game.effectsWorld.effectBones(of: actor)
        return bones[node]
            ?? bones.first { $0.key.caseInsensitiveCompare(node) == .orderedSame }?.value
    }

    private func bone(named node: String, of actor: ReferenceKey) -> RagdollBoneDefinition? {
        game.ragdoll.ragdollDefinition(of: actor)?.bones.first {
            $0.boneName.caseInsensitiveCompare(node) == .orderedSame
        }
    }
}
