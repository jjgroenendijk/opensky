// The race menu camera: where each framing stands and how a glide eases.

import OpenSkyCamera
import OpenSkyWorldInterface
import Testing

struct RaceMenuCameraTests {
    private let subject = RaceMenuCamera.Subject(
        base: SIMD3(0, 0, 120), facingYaw: 0, aspectRatio: 16 / 9, fieldOfViewY: .pi / 3
    )

    private func near(_ lhs: Float, _ rhs: Float, _ tolerance: Float = 0.01) -> Bool {
        abs(lhs - rhs) < tolerance
    }

    /// At 16:9 the face framing stands 56.25 units out, 4 below the eye, and looks back.
    @Test func theFaceFramingStandsInFrontAtTheScreensShape() {
        let pose = RaceMenuCamera.pose(.face, subject: subject)
        let flat = SIMD2(pose.eye.x, pose.eye.y)
        #expect(near((flat * flat).sum().squareRoot(), 56.25))
        #expect(near(pose.eye.z, 116))
        #expect(pose.eye.x > 0)
        // Looks back at the player, turned the extra 10 degrees.
        #expect(near(pose.yaw, .pi - 10 * .pi / 180))
        // The aim lands above the middle of the screen, so the view tilts down.
        #expect(pose.pitch < 0)
    }

    @Test func theBodyFramingStandsFurtherOutAndLooksLevel() {
        let pose = RaceMenuCamera.pose(.body, subject: subject)
        let flat = SIMD2(pose.eye.x, pose.eye.y)
        #expect(near((flat * flat).sum().squareRoot(), 98.4375))
        #expect(near(pose.eye.z, 100))
        #expect(near(pose.pitch, 0))
    }

    /// A Nord, 128 units tall: 122.24 above the feet.
    @Test func theBasePointIsMostOfTheBodyHeightAboveTheFeet() {
        let base = RaceMenuCamera.base(feet: SIMD3(1, 2, 3), bodyHeight: 128)
        #expect(near(base.z, 125.24))
        #expect(base.x == 1 && base.y == 2)
    }

    @Test func theEaseIsACosineThatHoldsAtItsEnds() {
        #expect(RaceMenuCamera.ease(-1) == 0)
        #expect(near(RaceMenuCamera.ease(0.25), 0.146, 0.001))
        #expect(near(RaceMenuCamera.ease(0.5), 0.5))
        #expect(RaceMenuCamera.ease(2) == 1)
    }

    @Test func aGlideMovesInAStraightLineAndTurnsTheShortWay() {
        let from = RaceMenuCamera.Pose(eye: .zero, yaw: 3, pitch: 0)
        let to = RaceMenuCamera.Pose(eye: SIMD3(10, 0, 0), yaw: -3, pitch: 0.2)
        let glide = RaceMenuCameraGlide(from: from, startTime: 5)
        let half = glide.pose(to: to, at: 5.5)
        #expect(near(half.eye.x, 5))
        #expect(near(half.pitch, 0.1))
        // From 3 to -3 the short way passes pi, not 0.
        #expect(half.yaw > 3)
        #expect(!glide.isDone(at: 5.9))
        #expect(glide.isDone(at: 6))
        #expect(glide.pose(to: to, at: 6) == RaceMenuCamera.Pose(
            eye: to.eye, yaw: 3 + (2 * .pi - 6), pitch: 0.2
        ))
    }

    /// The dialogue camera takes the last race menu pose as a fixed shot of the player.
    @Test func aPoseLooksAlongItsYawAndPitchAndBecomesAFixedShot() {
        let pose = RaceMenuCamera.Pose(eye: SIMD3(1, 2, 3), yaw: .pi / 2, pitch: 0)
        #expect(near(pose.forward.x, 0))
        #expect(near(pose.forward.y, 1))
        let shot = pose.cinematicPose
        #expect(near(shot.lookAt.y, 102))
        #expect(!shot.avoidsGeometry)
        let focus = DialogueCameraFocus(playerFrom: shot)
        #expect(focus.framesPlayer)
        #expect(focus.fixedPose == shot)
        #expect(focus.headPosition == shot.lookAt)
        #expect(focus.viewpoint == nil)
    }
}
