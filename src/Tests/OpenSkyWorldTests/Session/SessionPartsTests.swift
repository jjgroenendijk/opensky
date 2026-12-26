// The state a new session's audio, sky, rig, and motion parts start with.

import OpenSkyFormatsAnimation
import OpenSkyPlayer
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct SessionPartsTests {
    @Test func aNewSessionHasNoAudioWork() {
        let audio = SessionAudio()
        #expect(audio.worldAudio == nil)
        #expect(audio.lastAudioUpdateMS == 0)
    }

    @Test func aNewSessionRunsWeather() {
        let sky = SessionSky()
        #expect(sky.weatherEnabled)
        #expect(sky.currentResolvedWeather == nil)
    }

    @Test func aNewSessionHasNoPlayerBody() {
        let rigs = SessionRigs()
        #expect(rigs.playerBody == nil)
        #expect(rigs.firstPersonArmsEnabled)
    }

    /// Each view takes the height of its own skeleton's `Camera Control` bone.
    @Test func theShownRigChangesTheFieldOfView() {
        let rigs = SessionRigs()
        #expect(rigs.fieldOfViewOffset(isFirstPerson: true) == 0)
        #expect(rigs.fieldOfViewOffset(isFirstPerson: false) == 0)
        let body = PlayerScaleTests.body(scale: 1, animation: Self.cameraControl(height: 7.5))
        rigs.playerBody = body
        #expect(rigs.fieldOfViewOffset(isFirstPerson: true) == 0)
        #expect(rigs.fieldOfViewOffset(isFirstPerson: false) == 7.5)
        rigs.playerFirstPersonRig = PlayerFirstPersonRig(
            assembly: body.assembly, animation: Self.cameraControl(height: -20)
        )
        #expect(rigs.fieldOfViewOffset(isFirstPerson: true) == -20)
    }

    private static func cameraControl(height: Float) -> SkinnedPosePlayback {
        let bone = HKABonePose(
            translation: SIMD3(0, 0, height), rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: .one
        )
        let pose = SkinnedPoseBuffer()
        let playback = SkinnedPosePlayback(
            skeleton: HKASkeleton(
                name: nil, bones: [HKABone(name: "Camera Control", lockTranslation: false)],
                parentIndices: [-1], referencePose: [bone]
            ),
            pose: pose, models: []
        )
        pose.publish([bone])
        return playback
    }

    @Test func aNewSessionPlayerCanMove() {
        let motion = SessionMotion()
        #expect(!motion.isPlayerParalysed)
        #expect(motion.playerWalkPath.isEmpty)
    }

    @Test func aSeatedPlayerHeadMovesWithTheSeat() {
        let motion = SessionMotion()
        #expect(motion.seatedHeadInWorld == nil)
        var seat = matrix_identity_float4x4
        seat.columns.3 = SIMD4(100, 0, 50, 1)
        motion.playerSeat = seat
        motion.seatedHead = SIMD3(0, 10, 90)
        #expect(motion.seatedHeadInWorld == SIMD3(100, 10, 140))
    }
}
