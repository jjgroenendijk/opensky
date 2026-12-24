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

    /// A walker on the ground beyond this distance from the viewer, in view, or beyond
    /// `farUnseenDistance` out of view, takes its tilt from the navmesh.
    public static let farSeenDistance: Float = 4096
    public static let farUnseenDistance: Float = 2048
    /// The share of the way a far walker's tilt moves to its navmesh target each update.
    public static let farShare: Float = 0.3
    /// The cosine of the half angle of the view cone that counts as in view.
    public static let viewConeCosine: Float = cos(55 * .pi / 180)

    public static func isFar(distance: Float, seen: Bool) -> Bool {
        distance > (seen ? farSeenDistance : farUnseenDistance)
    }

    /// True when `point` lies in the view cone from `viewer` along `forward`. With no
    /// forward known, every point counts as in view.
    public static func isInView(
        _ point: SIMD3<Float>, viewer: SIMD3<Float>, forward: SIMD3<Float>?
    ) -> Bool {
        guard let forward, simd_length(forward) > 0 else { return true }
        let offset = point - viewer
        guard simd_length(offset) > 0 else { return true }
        return simd_dot(simd_normalize(offset), simd_normalize(forward)) >= viewConeCosine
    }

    /// The body's forward and right axes at walk yaw `yaw`, tilted by `tilt`: the pitch
    /// turns about the right axis, then the roll about the forward axis. A negative pitch
    /// raises the nose; a positive roll raises the right side.
    public static func bodyAxes(
        yaw: Float, tilt: Self
    ) -> (forward: SIMD3<Float>, right: SIMD3<Float>) {
        let flatForward = SIMD3(cos(yaw), sin(yaw), 0)
        let flatRight = SIMD3(sin(yaw), -cos(yaw), 0)
        let forward = flatForward * cos(tilt.pitch) + SIMD3(0, 0, -sin(tilt.pitch))
        let up = simd_cross(flatRight, forward)
        let right = flatRight * cos(tilt.roll) + up * sin(tilt.roll)
        return (forward, right)
    }

    /// Moves `farShare` of the way to `target`, on the flagged axes only.
    public mutating func approachFar(_ target: Self, frontBack: Bool, leftRight: Bool) {
        if frontBack {
            pitch += (target.pitch - pitch) * Self.farShare
        }
        if leftRight {
            roll += (target.roll - roll) * Self.farShare
        }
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

/// The axes a race leans on: the `RACE` `DATA` flags Tilt Front/Back and Tilt Left/Right.
nonisolated public struct GroundTiltFlags: Equatable, Sendable {
    public var frontBack: Bool
    public var leftRight: Bool

    public init(frontBack: Bool = false, leftRight: Bool = false) {
        self.frontBack = frontBack
        self.leftRight = leftRight
    }
}

/// How long an actor's tilt still follows the ground: 5 seconds after its last move or turn.
nonisolated public struct GroundTiltHold: Equatable, Sendable {
    public var seconds: Float = 0
    /// The facing at the last update, which a turn is measured from.
    private var forward: SIMD2<Float>?

    public init() {}

    /// Wanting to move, moving, or turning restarts the hold; else it counts down.
    public mutating func note(
        yaw: Float, wantedSpeed: Float, isMoving: Bool, frameTime: Float
    ) {
        let facing = SIMD2(cos(yaw), sin(yaw))
        let turned = forward.map { previous in
            let change = abs(facing - previous)
            return max(change.x, change.y) > GroundTilt.turnThreshold
        } ?? false
        forward = facing
        if wantedSpeed > GroundTilt.wantedSpeedThreshold || isMoving || turned {
            seconds = GroundTilt.holdSeconds
        } else {
            seconds = max(seconds - max(frameTime, 0), 0)
        }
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

    /// A step contact at `contact` sets the height of the nearer front or back probe and
    /// of the nearer left or right probe.
    public mutating func setStep(
        _ contact: SIMD3<Float>, feet: SIMD3<Float>,
        axes: (forward: SIMD3<Float>, right: SIMD3<Float>)
    ) {
        let offset = contact - feet
        if simd_dot(offset, axes.forward) >= 0 {
            front = contact.z
        } else {
            back = contact.z
        }
        if simd_dot(offset, axes.right) >= 0 {
            right = contact.z
        } else {
            left = contact.z
        }
    }
}
