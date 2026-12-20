// How a race with the tilt flags leans its body to the ground under it
// (docs/skyrim/actors/actor-tilt.md).

import Foundation
import simd

nonisolated public struct GroundTilt: Equatable, Sendable {
    /// The largest tilt either way, in radians (47 degrees).
    public static let limit: Float = 0.820
    /// The tilt moves `min(1, blendRate × frame time)` of the way to its target each update.
    public static let blendRate: Float = 10
    /// Seconds the tilt keeps updating after the actor last moved or turned.
    public static let holdSeconds: Float = 5
    /// A wanted speed, in game units per second, above this counts as moving.
    public static let wantedSpeedThreshold: Float = 0.05
    /// A change of a forward-vector component above this counts as turning.
    public static let turnThreshold: Float = 0.001
    /// A long body's probe ray starts this far above the probe, times the actor's scale,
    /// and looks `probeDepth` straight down.
    public static let probeRise: Float = 31
    public static let probeDepth: Float = 175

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
        return Self(
            pitch: frontBack ? clamp(simd_dot(normal, forward)) : 0,
            roll: leftRight ? clamp(-simd_dot(normal, right)) : 0
        )
    }

    /// The tilt a long body's four probe heights ask for. `span` is the distance between
    /// opposite probes. Ground higher ahead raises the nose; higher on the right raises the
    /// right side.
    public static func target(
        probes: LongBodyProbeHeights, span: Float, frontBack: Bool, leftRight: Bool
    ) -> Self {
        guard span > 0 else { return Self() }
        return Self(
            pitch: frontBack ? clamp(atan((probes.back - probes.front) / span)) : 0,
            roll: leftRight ? clamp(atan((probes.right - probes.left) / span)) : 0
        )
    }

    /// Moves `min(1, blendRate × frameTime)` of the way to `target`.
    public mutating func approach(_ target: Self, frameTime: Float) {
        let share = min(1, Self.blendRate * max(frameTime, 0))
        pitch += (target.pitch - pitch) * share
        roll += (target.roll - roll) * share
    }

    private static func clamp(_ value: Float) -> Float {
        min(max(value, -limit), limit)
    }
}

/// The ground height under each of a long body's four probes.
nonisolated public struct LongBodyProbeHeights: Equatable, Sendable {
    public var front: Float
    public var back: Float
    public var left: Float
    public var right: Float

    public init(front: Float, back: Float, left: Float, right: Float) {
        self.front = front
        self.back = back
        self.left = left
        self.right = right
    }
}
