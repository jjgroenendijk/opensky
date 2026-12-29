// The objects that stuck arrows sit in, as the arrows see them.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
public import simd

@MainActor
public protocol StuckArrowWorld {
    /// The moving part of `host` nearest `point`. Nil when the object moves as a whole.
    func arrowHostPart(of host: FormID, near point: SIMD3<Float>) -> Int?
    /// Where `host`, or its moving part, is now. Nil once it is picked up, disabled, deleted,
    /// destroyed, or unloaded, and for the land.
    func arrowHostPose(of host: FormID, part: Int?) -> float4x4?
    /// Draws the arrows that a host carried away from where they stuck.
    func poseStuckArrows(_ poses: [ReferenceKey: PlacedReference.Placement])
    /// Stores the place of an arrow whose host came to rest.
    func settleStuckArrow(_ key: ReferenceKey, at placement: PlacedReference.Placement)
}

extension StuckArrowWorld {
    public func arrowHostPart(of _: FormID, near _: SIMD3<Float>) -> Int? {
        nil
    }

    public func arrowHostPose(of _: FormID, part _: Int?) -> float4x4? {
        nil
    }

    public func poseStuckArrows(_: [ReferenceKey: PlacedReference.Placement]) {}

    public func settleStuckArrow(_: ReferenceKey, at _: PlacedReference.Placement) {}
}

extension ProjectileLandings {
    /// What `arrow` holds on to: nothing in the land, which never moves.
    func hold(of arrow: StuckProjectile, in world: any StuckArrowWorld) -> ArrowHold? {
        guard arrow.bounceVelocity == nil, let host = arrow.host else { return nil }
        let part = world.arrowHostPart(of: host, near: arrow.position)
        return world.arrowHostPose(of: host, part: part).map {
            ArrowHold(host: host, part: part, pose: $0, placement: arrow.placement)
        }
    }

    /// Carries each stuck arrow with its host, and removes it with its host.
    func followHosts() {
        guard let world = owner.world, !owner.stuck.isEmpty else { return }
        var poses: [ReferenceKey: PlacedReference.Placement] = [:]
        var orphans: [Int] = []
        for index in owner.stuck.indices {
            guard var hold = owner.stuck[index].arrow.hold, let key = owner.stuck[index].key
            else { continue }
            guard let pose = world.arrowHostPose(of: hold.host, part: hold.part) else {
                orphans.append(index)
                continue
            }
            switch hold.follow(pose) {
            case .rests: break
            case let .moves(placement): owner.stuck[index].arrow.placement = placement
            case .settles: world.settleStuckArrow(key, at: owner.stuck[index].arrow.placement)
            }
            owner.stuck[index].arrow.hold = hold
            if hold.hasMoved {
                poses[key] = owner.stuck[index].arrow.placement
            }
        }
        if !poses.isEmpty || owner.posesArrows {
            world.poseStuckArrows(poses)
            owner.posesArrows = !poses.isEmpty
        }
        owner.removeStuckArrows(orphans)
    }
}
