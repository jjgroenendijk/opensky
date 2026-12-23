// The race menu's own camera: a face and a body framing in front of the player, and
// a 1 s eased glide between poses. See docs/skyrim/ui/race-menu.md#the-camera.

public import OpenSkyWorldInterface
import simd

nonisolated public enum RaceMenuCamera {
    public enum Framing: Equatable, Sendable {
        case face
        case body
    }

    /// A camera pose: where it stands and where it looks. Yaw turns about +Z from +X;
    /// pitch looks up when positive.
    public struct Pose: Equatable, Sendable {
        public var eye: SIMD3<Float>
        public var yaw: Float
        public var pitch: Float

        public init(eye: SIMD3<Float>, yaw: Float, pitch: Float) {
            self.eye = eye
            self.yaw = yaw
            self.pitch = pitch
        }

        public var forward: SIMD3<Float> {
            SIMD3(cosf(yaw) * cosf(pitch), sinf(yaw) * cosf(pitch), sinf(pitch))
        }

        public var cinematicPose: CinematicCameraPose {
            CinematicCameraPose(eye: eye, lookAt: eye + forward * 100, avoidsGeometry: false)
        }
    }

    /// What a framing needs to know about the player and the screen.
    public struct Subject: Equatable, Sendable {
        /// The player's eye, the point the framing is built around.
        public var base: SIMD3<Float>
        /// The way the player faces, radians.
        public var facingYaw: Float
        /// Screen width over height.
        public var aspectRatio: Float
        public var fieldOfViewY: Float

        public init(base: SIMD3<Float>, facingYaw: Float, aspectRatio: Float, fieldOfViewY: Float) {
            self.base = base
            self.facingYaw = facingYaw
            self.aspectRatio = aspectRatio
            self.fieldOfViewY = fieldOfViewY
        }
    }

    struct Setting {
        /// Where the aim point lands, as a share of the screen from the top.
        let screenY: Float
        let distance: Float
        let aimDrop: Float
    }

    static func setting(_ framing: Framing) -> Setting {
        switch framing {
        case .face: Setting(screenY: 0.4, distance: 100, aimDrop: 4)
        case .body: Setting(screenY: 0.5, distance: 175, aimDrop: 20)
        }
    }

    /// The first-person base point: the feet plus 0.955 of the body height, where the body
    /// height is 128 x the race's height.
    public static func base(feet: SIMD3<Float>, bodyHeight: Float) -> SIMD3<Float> {
        feet + SIMD3(0, 0, bodyHeight * 0.955)
    }

    /// The turn both framings end with: 10 degrees counter-clockwise seen from above, about
    /// the vertical through the camera, so the player sits right of the screen's centre.
    static let extraTurn: Float = 10 * .pi / 180
    public static let glideSeconds: Double = 1

    /// The camera stands in front of the player at `distance x height / width`, at the
    /// height of the aim point, and tilts so the aim point lands at the framing's screen
    /// height. The turn comes after the aim.
    public static func pose(_ framing: Framing, subject: Subject) -> Pose {
        let setting = setting(framing)
        let aim = subject.base - SIMD3(0, 0, setting.aimDrop)
        let distance = setting.distance / max(subject.aspectRatio, 0.01)
        let facing = SIMD3(cosf(subject.facingYaw), sinf(subject.facingYaw), 0)
        let eye = aim + facing * distance
        let ndcY = (0.5 - setting.screenY) * 2
        let pitch = -atanf(ndcY * tanf(subject.fieldOfViewY / 2))
        return Pose(eye: eye, yaw: subject.facingYaw + .pi + extraTurn, pitch: pitch)
    }

    /// `s = (1 - cos(pi t)) / 2`, with the share of time `t` kept in 0 to 1.
    public static func ease(_ progress: Double) -> Float {
        let clamped = min(1, max(0, progress))
        return Float((1 - cos(Double.pi * clamped)) / 2)
    }

    /// The position moves in a straight line; the angles turn the short way.
    public static func blend(_ from: Pose, _ to: Pose, by share: Float) -> Pose {
        var yawStep = (to.yaw - from.yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if yawStep > .pi {
            yawStep -= 2 * .pi
        }
        if yawStep < -.pi {
            yawStep += 2 * .pi
        }
        return Pose(
            eye: simd_mix(from.eye, to.eye, SIMD3(repeating: share)),
            yaw: from.yaw + yawStep * share,
            pitch: from.pitch + (to.pitch - from.pitch) * share
        )
    }
}

/// One glide from a stored pose to a target the caller works out each frame, so a
/// target that moves, such as after a race change, is followed.
nonisolated public struct RaceMenuCameraGlide: Equatable, Sendable {
    public let from: RaceMenuCamera.Pose
    public let startTime: Double

    public init(from: RaceMenuCamera.Pose, startTime: Double) {
        self.from = from
        self.startTime = startTime
    }

    public func share(at now: Double) -> Float {
        RaceMenuCamera.ease((now - startTime) / RaceMenuCamera.glideSeconds)
    }

    public func isDone(at now: Double) -> Bool {
        now - startTime >= RaceMenuCamera.glideSeconds
    }

    public func pose(to target: RaceMenuCamera.Pose, at now: Double) -> RaceMenuCamera.Pose {
        RaceMenuCamera.blend(from, target, by: share(at: now))
    }
}
