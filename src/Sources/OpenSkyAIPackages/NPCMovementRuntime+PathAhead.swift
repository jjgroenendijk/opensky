// The rest of a walk, which a fighter's look at the threats round it reads
// (docs/skyrim/ai/danger-avoidance.md#when-a-threat-counts-for-an-actor).

public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension NPCMovementRuntime {
    /// The points `actor` still passes, the goal last. Empty when it does not walk.
    public func pathAhead(of actor: ReferenceKey) -> [SIMD3<Float>] {
        guard let mover = movers[actor], mover.state == .moving else { return [] }
        let points = Array(mover.path.waypoints.dropFirst(mover.waypointIndex))
        return points.isEmpty ? [mover.path.target] : points
    }
}
