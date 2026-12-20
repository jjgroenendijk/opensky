// A drawn shot waits until the shooter faces its target (docs/skyrim/formats/race-data.md, the aim
// angle tolerance).

import Foundation

/// One shot held at full draw until the target is inside the firing arc.
nonisolated public struct RangedFiringHold: Equatable, Sendable {
    /// `fCombatRangedProjectileFiringArc`, in degrees.
    public static let firingArcDegrees: Float = 30
    /// The hold checks the arc this often, in seconds.
    public static let checkInterval: Float = 0.25
    /// `fCombatRangedAttackMaximumHoldTime`, in seconds.
    public static let maximumHold: Float = 10

    public enum Decision: Equatable, Sendable {
        case fire
        case hold
        case giveUp
    }

    public private(set) var heldSeconds: Float = 0
    private var untilCheck: Float = 0

    public init() {}

    /// `yaw` and `directionToTarget` are yaws in radians, counter-clockwise from +X. The first
    /// step checks at once.
    public mutating func step(yaw: Float, directionToTarget: Float, deltaTime: Float) -> Decision {
        guard heldSeconds < Self.maximumHold else { return .giveUp }
        untilCheck -= deltaTime
        heldSeconds += deltaTime
        guard untilCheck <= 0 else { return .hold }
        untilCheck += Self.checkInterval
        return Self.isInArc(yaw: yaw, directionToTarget: directionToTarget) ? .fire : .hold
    }

    public static func isInArc(yaw: Float, directionToTarget: Float) -> Bool {
        let difference = remainder(directionToTarget - yaw, 2 * .pi)
        return abs(difference) <= firingArcDegrees * .pi / 180
    }
}
