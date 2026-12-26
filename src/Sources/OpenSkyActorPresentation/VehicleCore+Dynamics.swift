// A towed cart's motion along its tow line: the hitch holds the shaft tip with some play,
// so the cart lags a horse that starts, and its wheels hold it when the horse stops. The
// shaft tip cannot move across the line, so the front axle always points at the horse. See
// docs/skyrim/world/vehicles.md#towing and docs/skyrim/world/cart-tow-rig.md.

import OpenSkyFormatsMesh
import OpenSkyWorldInterface
import simd

/// The tow line's play and the wheels' friction. The game builds this from Havok bodies and
/// joints; these values give the lag seen in the game (docs/opensky/unverified-values.md).
nonisolated public struct VehicleTowSpring: Equatable, Sendable {
    /// How far the shaft tip may move along the line from its rest place.
    public var play: Float = 8
    /// The speed the wheels take off a free cart each second, as a share of gravity.
    public var friction: Float = 0.5
    /// Gravity, in units per second squared.
    public var gravity: Float = 9.81 * NIFCollisionModel.havokToEngineScale
    /// The longest step of the solver, in seconds.
    public var step: Float = 1.0 / 120

    public static let vanilla = Self()

    public init() {}
}

/// One frame of the tow line: how far the cart is past the link's length, and how the hitch
/// and the ground move it.
nonisolated struct VehicleTowInput {
    var stretch: Float
    /// The hitch's speed along the line.
    var hitchSpeed: Float
    /// The rise of the ground per unit along the line toward the hitch.
    var grade: Float
}

nonisolated extension VehicleCore {
    /// The cart's distance past the link's length after `dt`.
    static func towStep(
        _ motion: inout VehicleTowMotion, _ input: VehicleTowInput, dt: Float,
        spring: VehicleTowSpring = .vanilla
    ) -> Float {
        guard dt > 0, dt.isFinite else { return input.stretch }
        let steps = max(1, Int((dt / spring.step).rounded(.up)))
        let tick = dt / Float(steps)
        let brake = spring.friction * spring.gravity * tick
        let slope = -spring.gravity * input.grade / (1 + input.grade * input.grade).squareRoot()
        var stretch = input.stretch
        for _ in 0 ..< steps {
            // Inside the play the line is slack: only the slope and the wheels act.
            let free = motion.speed + slope * tick
            motion.speed = abs(free) <= brake ? 0 : free - (free > 0 ? brake : -brake)
            stretch += (input.hitchSpeed - motion.speed) * tick
            if abs(stretch) > spring.play {
                stretch = stretch > 0 ? spring.play : -spring.play
                motion.speed = input.hitchSpeed
            }
        }
        return stretch
    }
}

nonisolated extension VehicleCore {
    /// The follower's distance behind the hitch this frame, after the tow line's spring;
    /// points `tow.heading` at the hitch. On the first frame, the link's length.
    /// The follower moves along the line from where it was toward the hitch.
    static func towDistance(
        _ tow: inout VehicleTow, hitch: SIMD4<Float>, ground: (SIMD3<Float>) -> Float?,
        dt: Float
    ) -> Float {
        let flat = SIMD2(hitch.x - tow.position.x, hitch.y - tow.position.y)
        let target = simd_length(flat) > 0.001 ? atan2(flat.x, flat.y) : tow.heading
        let here = SIMD3(hitch.x, hitch.y, hitch.z)
        defer { tow.motion.hitch = here }
        tow.heading = target
        guard let last = tow.motion.hitch else { return tow.length }
        guard dt > 0, dt.isFinite else {
            // A frame with no time, such as a paused one, leaves a cart whose hitch
            // stood still where it is; a hitch that jumped takes it to the link's length.
            guard simd_distance_squared(last, here) < 1e-8 else { return tow.length }
            return simd_length(flat)
        }
        let line = SIMD2(sin(target), cos(target))
        let moved = here - last
        let hitchSpeed = simd_dot(SIMD2(moved.x, moved.y), line) / dt
        let top = max(tow.position.z, hitch.z) + groundSearchHeight
        let rise = slope(
            from: ground(SIMD3(tow.position.x, tow.position.y, top)),
            to: ground(SIMD3(hitch.x, hitch.y, top)), tow.length
        )
        let input = VehicleTowInput(
            // The hitch has already moved this frame, and the step adds that move itself.
            stretch: simd_length(flat) - tow.length - hitchSpeed * dt,
            hitchSpeed: hitchSpeed, grade: tan(rise)
        )
        return tow.length + towStep(&tow.motion, input, dt: dt)
    }
}
