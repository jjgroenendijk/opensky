// How a race with the tilt flags leans its body to the ground under it
// (docs/formats/race-data.md, the ground tilt of `0x8` and `0x10`).

import Foundation
import simd

nonisolated public struct GroundTilt: Equatable, Sendable {
    /// The largest tilt either way, in radians (47 degrees).
    public static let limit: Float = 0.820
    /// The share of the way to the target a moving actor's tilt covers each update.
    public static let approachShare: Float = 0.3

    /// Radians about the actor's own right axis (front and back) and forward axis.
    public var pitch: Float = 0
    public var roll: Float = 0

    public init(pitch: Float = 0, roll: Float = 0) {
        self.pitch = pitch
        self.roll = roll
    }

    /// The tilt the ground normal asks for, for an actor at walk yaw `yaw`: the roll is
    /// minus the normal's sideways part and the pitch its forward part, as angles.
    public static func target(
        normal: SIMD3<Float>, yaw: Float, frontBack: Bool, leftRight: Bool
    ) -> Self {
        let forward = SIMD3(cos(yaw), sin(yaw), 0)
        let right = SIMD3(sin(yaw), -cos(yaw), 0)
        let clamp = { (value: Float) in min(max(value, -limit), limit) }
        return Self(
            pitch: frontBack ? clamp(simd_dot(normal, forward)) : 0,
            roll: leftRight ? clamp(-simd_dot(normal, right)) : 0
        )
    }

    /// Moves `approachShare` of the way to `target`.
    public mutating func approach(_ target: Self) {
        pitch += (target.pitch - pitch) * Self.approachShare
        roll += (target.roll - roll) * Self.approachShare
    }
}
