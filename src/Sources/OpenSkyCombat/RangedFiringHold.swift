// A drawn shot waits for its hold time, then until the shooter faces its target and the way is
// free. See docs/skyrim/combat/archery.md#range-and-timing.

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
    /// How long the draw is held before the first check. Nil until the first step picks it.
    private(set) var holdSeconds: Float?
    /// How long the release takes until the shot leaves. Nil until the graph can tell.
    var releaseSeconds: Float?
    private var check = FiringCheck()

    public init() {}

    /// Whether the shot that leaves now aims a large blast at the normal point.
    var aimsNormally: Bool {
        check.aimsNormally
    }

    /// Where the shot that leaves now goes, as its test found it.
    var aim: SIMD3<Float>? {
        check.aim
    }

    /// Picks the hold time at the first step after full draw.
    mutating func pickHold(_ seconds: () -> Float) {
        holdSeconds = holdSeconds ?? seconds()
    }

    /// The first check follows the hold time at once. `test` tests the range and the line of fire,
    /// and gets
    /// whether a large blast aims at the normal point.
    public mutating func step(
        facing: @autoclosure () -> CombatShotFacing, deltaTime: Float,
        test: (Bool) -> CombatShotTest
    ) -> Decision {
        guard heldSeconds < Self.maximumHold else { return .giveUp }
        heldSeconds += deltaTime
        guard heldSeconds >= holdSeconds ?? 0 else { return .hold }
        let fires = check.step(facing: facing, deltaTime: deltaTime, test: test)
        return fires ? .fire : .hold
    }

    /// The arc is the full width, so half of it lies to each side.
    public static let halfArc = firingArcDegrees / 2 * .pi / 180
}
