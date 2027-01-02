// The third-person camera's turn around a player that stands still. The character keeps its
// heading until the turn ends (docs/skyrim/camera/player-camera.md#the-free-turn).

import Foundation
public import OpenSkyRenderCore

nonisolated public struct FreeTurn: Equatable, Sendable {
    /// Radians of turn per second for a look input of 1.
    public static let rate: Float = 3
    /// Where the camera looks after a ride, in radians to the right.
    public static let yawAfterRide: Float = 0.32

    /// What lets the camera turn freely in a frame.
    public struct Conditions: Equatable, Sendable {
        /// The player stands still with the weapon away and does not shout.
        public var isAtRest: Bool
        /// The Toggle POV key is held and the player stands still.
        public var isKeyHeld: Bool

        public init(isAtRest: Bool, isKeyHeld: Bool) {
            self.isAtRest = isAtRest
            self.isKeyHeld = isKeyHeld
        }
    }

    private enum Cause {
        case rest, key
    }

    /// Radians on top of the player's own view: yaw to the left, as the camera's own, and pitch up.
    public private(set) var yaw: Float
    public private(set) var pitch: Float
    /// Nil while the camera looks where the player does.
    private var cause: Cause?

    public init(yaw: Float = 0, pitch: Float = 0) {
        self.yaw = yaw
        self.pitch = pitch
        cause = yaw == 0 && pitch == 0 ? nil : .rest
    }

    public static let afterRide = FreeTurn(yaw: -yawAfterRide)

    public var isZero: Bool {
        yaw == 0 && pitch == 0
    }

    /// One frame in third person. `look` is right and up in the game's look input. Returns
    /// whether the turn took the look, so the player's own view must not.
    public mutating func advance(
        _ conditions: Conditions, look: SIMD2<Float>, dt: Float, own camera: inout FreeFlyCamera
    ) -> Bool {
        guard conditions.isAtRest || conditions.isKeyHeld else {
            end(in: &camera)
            return false
        }
        if !conditions.isAtRest, cause == .rest {
            end(in: &camera)
        }
        cause = conditions.isAtRest ? .rest : .key
        yaw -= Self.rate * look.x * max(dt, 0)
        if !conditions.isKeyHeld {
            pitch += Self.rate * look.y * max(dt, 0)
        }
        pitch = FreeFlyCamera.clampPitch(camera.pitch + pitch) - camera.pitch
        return true
    }

    /// The character turns to where the camera looks. A turn of the held key alone is dropped.
    public mutating func end(in camera: inout FreeFlyCamera) {
        if cause == .rest {
            camera.yaw += yaw
            camera.pitch = FreeFlyCamera.clampPitch(camera.pitch + pitch)
        }
        self = FreeTurn()
    }

    /// The camera that looks around the player.
    public func turned(_ camera: FreeFlyCamera) -> FreeFlyCamera {
        var turned = camera
        turned.yaw += yaw
        turned.pitch = FreeFlyCamera.clampPitch(camera.pitch + pitch)
        return turned
    }
}

nonisolated extension CameraInput {
    /// The frame's look in the game's look input, right and up. A normal turn is this times pi
    /// and the frame time, and a normal pitch is this times `pitchPerLook`.
    public var gameLook: SIMD2<Float> {
        guard dt > 0 else { return .zero }
        return SIMD2(lookRight / (.pi * dt), lookUp / Self.pitchPerLook)
            * FreeFlyCamera.lookSensitivity
    }

    private static let pitchPerLook: Float = 0.1
}
