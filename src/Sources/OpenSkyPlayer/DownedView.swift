// The camera on a player in bleedout or death: it looks at the pelvis from one side, turns on
// when that side is blocked, and glides back at the end. Pure.
// See docs/skyrim/physics/bleedout.md#the-bleedout-camera.

import Foundation
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
public import simd

nonisolated public struct DownedView: Equatable, Sendable {
    public static let distance: Float = 200
    /// Radians the camera looks down.
    static let tilt: Float = .pi / 6
    public static let probeRadius: Float = 5
    public static let sideCount = 4
    /// The turn to the next side, in radians. The game uses the number of degrees of a
    /// quarter turn as radians.
    static let sideStep: Float = 90
    static let returnSeconds: Float = 0.5
    /// World time while an essential player is down.
    public static let bleedoutTimeScale: Float = 0.8

    public enum Phase: Equatable, Sendable {
        case off
        case down(side: Float, slowsTime: Bool)
        case returning(from: FreeFlyCameraPose, elapsed: Float)
    }

    public private(set) var phase = Phase.off
    private var lastPose: FreeFlyCameraPose?

    public init() {}

    public var isDown: Bool {
        if case .down = phase {
            return true
        }
        return false
    }

    public var timeScale: Float {
        if case .down(_, slowsTime: true) = phase {
            return Self.bleedoutTimeScale
        }
        return 1
    }

    public mutating func apply(_ change: DownedViewChange) {
        switch change {
        case let .begin(side, slowsTime):
            phase = .down(side: side, slowsTime: slowsTime)
        case .end:
            guard isDown else { return }
            phase = lastPose.map { .returning(from: $0, elapsed: 0) } ?? .off
        case .drop:
            phase = .off
        }
        if !isDown {
            lastPose = nil
        }
    }

    /// `delta` is real time.
    public mutating func advance(by delta: Float) {
        guard case let .returning(start, elapsed) = phase else { return }
        let now = elapsed + max(delta, 0)
        phase = now < Self.returnSeconds ? .returning(from: start, elapsed: now) : .off
    }

    /// The camera to draw in the place of `live`, or nil for the own view. `focus` is what it
    /// looks at; `reach` answers how far the camera gets from there along an offset, and
    /// whether that place is free.
    public mutating func picture(
        live: FreeFlyCamera, focus: SIMD3<Float>,
        reach: (_ offset: SIMD3<Float>) -> (distance: Float, isFree: Bool)
    ) -> FreeFlyCamera? {
        switch phase {
        case .off: return nil
        case let .returning(start, elapsed):
            return start.blended(to: FreeFlyCameraPose(live), share: elapsed / Self.returnSeconds)
                .camera
        case .down(var side, let slowsTime):
            var found = reach(Self.offset(side: side))
            for _ in 1 ..< Self.sideCount where !found.isFree {
                side = remainder(side + Self.sideStep, 2 * .pi)
                found = reach(Self.offset(side: side))
            }
            phase = .down(side: side, slowsTime: slowsTime)
            let eye = focus + Self.offset(side: side) * (found.distance / Self.distance)
            let camera = FreeFlyCamera(position: eye, yaw: side + .pi, pitch: -Self.tilt)
            lastPose = FreeFlyCameraPose(camera)
            return camera
        }
    }

    static func offset(side: Float) -> SIMD3<Float> {
        SIMD3(cos(side) * cos(tilt), sin(side) * cos(tilt), sin(tilt)) * distance
    }
}

/// A camera's place and its turn as a quaternion, to go from one to another.
nonisolated public struct FreeFlyCameraPose: Equatable, Sendable {
    public var position: SIMD3<Float>
    public var rotation: simd_quatf

    public init(_ camera: FreeFlyCamera) {
        position = camera.position
        rotation = Self.turn(yaw: camera.yaw, pitch: camera.pitch)
            * simd_quatf(angle: camera.roll, axis: SIMD3(1, 0, 0))
    }

    private static func turn(yaw: Float, pitch: Float) -> simd_quatf {
        simd_quatf(angle: yaw, axis: SIMD3(0, 0, 1))
            * simd_quatf(angle: -pitch, axis: SIMD3(0, 1, 0))
    }

    /// Straight in place, and along the shortest arc in rotation.
    func blended(to goal: FreeFlyCameraPose, share: Float) -> FreeFlyCameraPose {
        let part = simd_clamp(share, 0, 1)
        var result = self
        result.position = position + (goal.position - position) * part
        result.rotation = simd_slerp(rotation, goal.rotation, part)
        return result
    }

    var camera: FreeFlyCamera {
        let ahead = rotation.act(SIMD3(1, 0, 0))
        let yaw = atan2(ahead.y, ahead.x)
        let pitch = asin(simd_clamp(ahead.z, -1, 1))
        let up = Self.turn(yaw: yaw, pitch: pitch).inverse.act(rotation.act(SIMD3(0, 0, 1)))
        var camera = FreeFlyCamera(position: position, yaw: yaw, pitch: pitch)
        camera.roll = atan2(-up.y, up.z)
        return camera
    }
}
