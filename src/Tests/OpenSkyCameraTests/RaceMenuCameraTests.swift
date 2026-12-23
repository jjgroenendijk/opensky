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
        // Stands straight in front, looks back, then turns 10 degrees counter-clockwise, so
        // the player sits right of the centre.
        #expect(near(pose.eye.y, 0))
        #expect(near(pose.yaw, .pi + 10 * .pi / 180))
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

    /// A tab change glides 1 s, and a reloaded model snaps the camera to its framing.
    @Test func aShotGlidesBetweenFramingsAndSnapsAfterAReload() {
        let player = RaceMenuCamera.Pose(eye: SIMD3(-100, 0, 120), yaw: 0, pitch: 0)
        var shot = RaceMenuShot(from: player, framing: .face, modelReloads: 0, at: 0)
        let face = RaceMenuCamera.pose(.face, subject: subject)
        let body = RaceMenuCamera.pose(.body, subject: subject)
        shot.show(.face, of: subject, modelReloads: 0, at: 0)
        #expect(shot.lastPose == player)
        shot.show(.face, of: subject, modelReloads: 0, at: 1)
        #expect(near(shot.lastPose.eye.x, face.eye.x))
        shot.show(.body, of: subject, modelReloads: 0, at: 2)
        #expect(near(shot.lastPose.eye.x, face.eye.x), "the glide starts where the camera is")
        shot.show(.body, of: subject, modelReloads: 1, at: 2.1)
        #expect(shot.lastPose == body, "no glide after a reload")
        #expect(shot.facingYaw == 0)
    }

    @Test func aShotGoesBackToTheStoredPoseIn1Second() {
        let player = RaceMenuCamera.Pose(eye: SIMD3(-100, 0, 120), yaw: 0, pitch: 0)
        var shot = RaceMenuShot(from: player, framing: .body, modelReloads: 0, at: 0)
        shot.show(.body, of: subject, modelReloads: 0, at: 1)
        let start = shot.lastPose
        #expect(shot.goBack(to: player, at: 5) == true)
        #expect(near(shot.lastPose.eye.x, start.eye.x))
        #expect(shot.goBack(to: player, at: 5.5) == true)
        #expect(near(shot.lastPose.eye.x, (start.eye.x + player.eye.x) / 2, 0.1))
        #expect(shot.goBack(to: player, at: 6) == false)
    }
}
