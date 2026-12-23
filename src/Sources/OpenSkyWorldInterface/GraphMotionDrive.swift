// Who moves and who turns an actor, from two flags its behaviour graph publishes
// (docs/skyrim/animation/actor-state-graph.md#outputs-the-graph-publishes).

public import OpenSkyBehavior

nonisolated public struct GraphMotionDrive: Equatable, Sendable {
    public static let animationDriven = "bAnimationDriven"
    public static let allowRotation = "bAllowRotation"

    /// The clip's root travel moves the actor, not the game's speed.
    public let clipMoves: Bool
    /// The clip's root turn turns the actor, not the game or the controls.
    public let clipTurns: Bool

    public init(flag: (String) -> Bool) {
        let keepsTurning = flag(Self.allowRotation)
        clipMoves = keepsTurning || flag(Self.animationDriven)
        clipTurns = clipMoves && !keepsTurning
    }
}

nonisolated extension BehaviorGraphInstance {
    /// Whether the flag `name` is set; a flag the graph does not declare is not.
    public func isSet(_ name: String) -> Bool {
        (variable(named: name)?.realValue ?? 0) != 0
    }
}
