// The turn, the half, and the side an actor moves in, and the two events that hold and release
// the blend of the movement directions (docs/skyrim/animation/locomotion-graph.md).

import simd

/// What the graph variables `TurnDelta` and `Direction` say, in the steps the game acts on.
nonisolated public struct MovementHeading: Equatable, Sendable {
    /// The turn rate that counts as a turn, in degrees per second.
    public static let turningRate: Float = 1

    /// The turn, half, or side last entered. Nil for a turn means no turn.
    public var turn: LocomotionAction?
    public var half = LocomotionAction.moveForward
    public var side: LocomotionAction?

    public init() {}

    /// `turnDelta` is positive to the left, and `direction` is 0.25 to the right.
    public init(turnDelta: Float, direction: Float) {
        if abs(turnDelta) >= Self.turningRate {
            turn = turnDelta > 0 ? .turnLeft : .turnRight
        }
        half = direction < 0.25 || direction >= 0.75 ? .moveForward : .moveBackward
        if direction > 0 {
            side = direction <= 0.5 ? .moveRight : .moveLeft
        }
    }

    public func actions(after old: MovementHeading) -> [LocomotionAction] {
        var actions: [LocomotionAction] = []
        if turn != old.turn {
            actions.append(turn ?? .turnStop)
        }
        if half != old.half {
            actions.append(half)
        }
        if let side, side != old.side {
            actions.append(side)
        }
        return actions
    }
}

/// Finds the starts, stops, and turns back of an actor from its velocities, in units per
/// second (docs/skyrim/animation/locomotion-graph.md#starting-stopping-and-turning-back).
nonisolated public struct MovementBlendHold: Equatable, Sendable {
    public static let movingSpeed: Float = 5

    /// True while the actor brakes to turn back.
    public private(set) var isHeld = false

    public init() {}

    /// The cyclic event of one step, or nil.
    public mutating func event(
        from present: SIMD2<Float>, wished: SIMD2<Float>, to new: SIMD2<Float>
    ) -> String? {
        let wishes = Self.moves(wished)
        if isHeld {
            let isDone = wishes ? Self.moves(new) && simd_dot(new, wished) >= 0 : !Self.moves(new)
            guard isDone else { return nil }
            isHeld = false
            return ActorGraphNames.cyclicCrossBlend
        }
        if Self.moves(present), wishes, simd_dot(present, wished) < 0 {
            isHeld = true
            return ActorGraphNames.cyclicFreeze
        }
        guard Self.moves(present) != Self.moves(new) else { return nil }
        if Self.moves(new) {
            return ActorGraphNames.cyclicCrossBlend
        }
        return wishes ? nil : ActorGraphNames.cyclicFreeze
    }

    public static func moves(_ velocity: SIMD2<Float>) -> Bool {
        simd_length(velocity) >= movingSpeed
    }
}
