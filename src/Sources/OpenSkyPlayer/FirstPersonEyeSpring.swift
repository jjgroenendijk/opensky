// The first-person eye trails the body on a damped spring, so a step or a small drop does
// not jerk the view. See docs/skyrim/camera/vehicle-camera.md#the-first-person-spring.

import simd

nonisolated public struct FirstPersonEyeSpring: Equatable, Sendable {
    /// The share of the leftover offset kept after one second, vertically and horizontally.
    public static let verticalKeptPerSecond: Float = 0.001
    public static let horizontalKeptPerSecond: Float = 0.0001
    /// An eye jump longer than this, such as a teleport, snaps the view.
    public static let resetDistance: Float = 300
    /// A body faster than this across the ground, in units a second, has no trail. A step
    /// up is a vertical snap, not body speed, so it keeps its trail.
    public static let fadeSpeed: Float = 500
    /// How fast the spring comes back after a vehicle link ends, per second.
    public static let weightRise: Float = 1.5

    /// Where the drawn eye is, less where the body puts it.
    public private(set) var offset: SIMD3<Float> = .zero
    /// 0 while the player has a vehicle link; rises back to 1 after it.
    public private(set) var weight: Float = 1
    private var lastTarget: SIMD3<Float>?

    public init() {}

    /// The drawn eye for the body's eye `target` after `dt` seconds. Example: a 20-unit step
    /// up leaves `-20 * 0.001^dt` of offset after one frame.
    public mutating func follow(_ target: SIMD3<Float>, dt: Float, linked: Bool) -> SIMD3<Float> {
        defer { lastTarget = target }
        weight = linked ? 0 : min(weight + Self.weightRise * max(dt, 0), 1)
        guard let lastTarget, dt > 0 else { return target + offset * weight }
        let moved = target - lastTarget
        let distance = simd_length(moved)
        let groundSpeed = simd_length(SIMD2(moved.x, moved.y)) / dt
        guard
            !linked, distance <= Self.resetDistance, groundSpeed <= Self.fadeSpeed
        else {
            offset = .zero
            return target
        }
        offset -= moved
        let horizontal = powf(Self.horizontalKeptPerSecond, dt)
        offset *= SIMD3(horizontal, horizontal, powf(Self.verticalKeptPerSecond, dt))
        return target + offset * weight
    }

    /// Snaps the view to the body, as a teleport does.
    public mutating func reset() {
        offset = .zero
        lastTarget = nil
    }
}
