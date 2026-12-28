// The third-person framing of the session: which offset the eye has beside its orbit point, on
// foot and on a mount. See docs/skyrim/camera/player-camera.md#the-third-person-pivot.

import OpenSkyPlayer
import OpenSkyWorldInterface

extension SessionMotion {
    /// The offset on foot the camera shows, and the one it glides to.
    public var thirdPersonOffset: SIMD3<Float> {
        framing.offset
    }

    public var thirdPersonTargetOffset: SIMD3<Float> {
        framing.target
    }

    /// The offset of the view now: the mount's own while the player rides.
    public var thirdPersonViewOffset: SIMD3<Float> {
        framing.riderOffset ?? framing.offset
    }

    public func setThirdPersonOffset(_ offset: SIMD3<Float>) {
        framing = ThirdPersonFraming(target: offset)
    }

    /// The camera's distance from its orbit point for a view at `pitch`.
    func thirdPersonDistance(pitch: Float) -> Float {
        guard let zoom = rideView.zoom?.zoom else {
            return PointOfViewToggle.distance(zoom: pointOfView.zoom)
        }
        return ThirdPersonCamera.mountDistance(
            PointOfViewToggle.distance(zoom: zoom, onFlyingMount: rideView.kind == .dragon),
            pitch: pitch
        )
    }

    /// Hears the frame's camera events and glides the offset. First person keeps the offset at
    /// its target, so the next third-person view starts there.
    func advanceFraming(
        events: [String], rightHandType: Int32, isThirdPerson: Bool, dt: Float
    ) {
        for name in events {
            seatedLook.hear(name)
            framing.hear(name)
        }
        framing.note(isBeast: isPlayerBeast?() == true)
        framing.note(
            rightHandType: rightHandType, isRiding: playerMount?.isMountActive == true
        )
        guard isThirdPerson else {
            framing.snap()
            return
        }
        framing.advance(mount: playerMount?.cameraOffset, dt: dt)
    }
}
