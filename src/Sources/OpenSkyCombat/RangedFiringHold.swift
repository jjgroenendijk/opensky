// A drawn shot waits until the shooter faces its target (docs/skyrim/formats/race-data.md, the aim
// angle tolerance).

import Foundation

/// One shot held at full draw until the target is inside the firing arc and the way is free.
nonisolated public struct RangedFiringHold: Equatable, Sendable {
    /// `fCombatRangedProjectileFiringArc`, in degrees.
    public static let firingArcDegrees: Float = 30
    /// The hold checks the arc and the line of fire this often, in seconds.
    public static let checkInterval: Float = 0.25
    /// `fCombatRangedAttackMaximumHoldTime`, in seconds.
    public static let maximumHold: Float = 10

    public enum Decision: Equatable, Sendable {
        case fire
        case hold
        case giveUp
    }

    public private(set) var heldSeconds: Float = 0
    private var check = FiringCheck()

    public init() {}

    /// Whether the shot that leaves now aims a large blast at the normal point.
    var aimsNormally: Bool {
        check.aimsNormally
    }

    /// `yaw` and `directionToTarget` are yaws in radians, counter-clockwise from +X. The first
    /// step checks at once. `isClear` tests the line of fire, and gets whether a large blast
    /// aims at the normal point.
    public mutating func step(
        yaw: Float, directionToTarget: Float, deltaTime: Float, isClear: (Bool) -> Bool
    ) -> Decision {
        guard heldSeconds < Self.maximumHold else { return .giveUp }
        heldSeconds += deltaTime
        let fires = check.step(
            yaw: yaw, directionToTarget: directionToTarget, deltaTime: deltaTime,
            isClear: isClear
        )
        return fires ? .fire : .hold
    }

    /// The arc is the full width, so half of it lies to each side.
    public static func isInArc(yaw: Float, directionToTarget: Float) -> Bool {
        let difference = remainder(directionToTarget - yaw, 2 * .pi)
        return abs(difference) <= firingArcDegrees / 2 * .pi / 180
    }
}
