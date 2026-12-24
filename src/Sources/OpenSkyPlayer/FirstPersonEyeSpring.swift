// The first-person eye trails the body on a spring, so a step or a small drop does not jerk
// the view. See docs/skyrim/camera/vehicle-camera.md#the-first-person-spring.

import simd

nonisolated public struct FirstPersonEyeSpring: Equatable, Sendable {
    /// The share of the gap kept after one second, on the ground axes and up.
    public static let keptPerSecond = SIMD3<Float>(0.0001, 0.0001, 0.001)
    /// The share of the trailing point's last movement added to the offset.
    public static let movementShare = SIMD3<Float>(0.4, 0.4, 0.6)
    /// A gap longer than this, such as after a teleport, snaps the view.
    public static let resetDistance: Float = 300
    /// Above this speed of the trailing point, in units a second, the spring fades out.
    public static let fadeSpeed: Float = 500
    /// How fast the weight falls and rises, per second.
    public static let weightRate: Float = 1.5

    /// Where the drawn eye is, less where the body puts it.
    public private(set) var offset: SIMD3<Float> = .zero
    /// 1 while the spring is fully on, 0 when it is off.
    public private(set) var weight: Float = 1
    /// The trailing point, which is the last body position plus the offset, and its velocity.
    private var trail: SIMD3<Float>?
    private var velocity: SIMD3<Float> = .zero

    public init() {}

    /// The eye's offset for a body now at `body`, `dt` seconds after the last frame. The
    /// spring fades out while `isFading`: on a mount and with a vehicle link.
    public mutating func follow(
        _ body: SIMD3<Float>, dt: Float, isFading: Bool
    ) -> SIMD3<Float> {
        defer { trail = body + offset }
        let gap = (trail ?? body) - body
        guard simd_length(gap) <= Self.resetDistance else {
            offset = .zero
            velocity = .zero
            return offset
        }
        let isTooFast = simd_length(velocity) > Self.fadeSpeed
        let change = Self.weightRate * max(dt, 0)
        weight = min(max(weight + (isFading || isTooFast ? -change : change), 0), 1)
        guard dt > 0 else {
            offset = weight * gap
            velocity = .zero
            return offset
        }
        let kept = SIMD3(
            powf(Self.keptPerSecond.x, dt), powf(Self.keptPerSecond.y, dt),
            powf(Self.keptPerSecond.z, dt)
        )
        offset = weight * (gap * kept + Self.movementShare * dt * velocity)
        velocity = (offset - gap) / dt
        return offset
    }

    /// Snaps the view to the body, as a teleport does.
    public mutating func reset() {
        offset = .zero
        velocity = .zero
        trail = nil
    }
}
