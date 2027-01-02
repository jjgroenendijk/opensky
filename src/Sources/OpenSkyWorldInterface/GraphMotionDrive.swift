// Who moves and who turns an actor, from two flags its behaviour graph publishes
// (docs/skyrim/animation/actor-state-graph.md#outputs-the-graph-publishes).

public import OpenSkyBehavior
import simd

nonisolated public struct GraphMotionDrive: Equatable, Sendable {
    public static let animationDriven = "bAnimationDriven"
    public static let allowRotation = "bAllowRotation"

    /// The clip's root travel moves the actor, not the game's speed. Its root turn always
    /// turns the actor too.
    public let clipMoves: Bool
    /// Only the clip turns the actor: the game and the controls add nothing.
    public let dropsOtherTurns: Bool

    public init(flag: (String) -> Bool) {
        let keepsTurning = flag(Self.allowRotation)
        clipMoves = keepsTurning || flag(Self.animationDriven)
        dropsOtherTurns = clipMoves && !keepsTurning
    }
}

nonisolated extension BehaviorGraphInstance {
    /// Whether the flag `name` is set; a flag the graph does not declare is not.
    public func isSet(_ name: String) -> Bool {
        (variable(named: name)?.realValue ?? 0) != 0
    }
}

nonisolated extension BehaviorRootMotion {
    /// The counter-clockwise turn about +Z, radians.
    public var yaw: Float {
        let quaternion = rotation.vector
        return atan2(
            2 * (quaternion.w * quaternion.z + quaternion.x * quaternion.y),
            1 - 2 * (quaternion.y * quaternion.y + quaternion.z * quaternion.z)
        )
    }
}
