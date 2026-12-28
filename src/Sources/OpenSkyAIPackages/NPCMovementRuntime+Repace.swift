// A new speed for a walk that already runs.

public import OpenSkyFormatsESM
public import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension NPCMovementRuntime {
    /// Keeps `actor`'s running walk to `target` and gives it this gait and speed. A
    /// repeated order then keeps its count of steps that made no progress.
    /// - Returns: false when no walk to `target` runs.
    public mutating func repace(
        _ actor: ReferenceKey, to target: SIMD3<Float>, gait: LocomotionGait?,
        walkRunBlend: Float?
    ) -> Bool {
        guard
            let mover = movers[actor], mover.state == .moving,
            simd_distance(mover.requestedGoal, target) <= NPCMover.waypointTolerance
        else { return false }
        movers[actor]?.preferredGait = gait
        movers[actor]?.walkRunBlend = walkRunBlend
        return true
    }

    /// Lets a fighter that slows down at its target brake at the harder combat rate.
    public mutating func setHardBraking(_ brakesHard: Bool, of actor: ReferenceKey) {
        movers[actor]?.brakesHard = brakesHard
    }

    /// Keeps the face of a fighter that walks on `point`, or with nil lets it face its way.
    /// - Returns: false when no fighter's walk runs.
    @discardableResult
    public mutating func faceWalk(of actor: ReferenceKey, on point: SIMD3<Float>?) -> Bool {
        guard let mover = movers[actor], mover.isCombat, mover.state == .moving else {
            return false
        }
        movers[actor]?.facePoint = point
        return true
    }
}
