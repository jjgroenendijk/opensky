// Head tracking: glances, the settings, and the head motion of a spoken line.

@testable import OpenSkyActorPresentation
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsTesting
import OpenSkyGameData
import simd
import Testing

@MainActor
struct HeadTrackingTests {
    /// A look point keeps its distance from the eye while a glance turns it.
    @Test func aGlanceTurnsTheLookPointAboutTheEye() {
        let eye = SIMD3<Float>(0, 0, 120)
        let ahead = SIMD3<Float>(0, 100, 120)
        #expect(HeadTrackingCore.turned(ahead, about: eye, by: .forward) == ahead)
        let left = HeadTrackingCore.turned(
            ahead, about: eye, by: HeadLook(yaw: .pi / 2, pitch: 0)
        )
        #expect(simd_distance(left, SIMD3(-100, 0, 120)) < 0.01)
        let above = HeadTrackingCore.turned(
            ahead, about: eye, by: HeadLook(yaw: 0, pitch: .pi / 2)
        )
        #expect(simd_distance(above, SIMD3(0, 0, 220)) < 0.01)
    }

    @Test func glancesFollowTheirTimerAndStayInRange() {
        let quiet = HeadTrackingSettings.vanilla.idle
        #expect(HeadTrackingCore.glance(at: 2.5, seed: 9, timing: quiet) == .forward)
        let timing = HeadGlanceTiming(
            offsetMin: 5, offsetMax: 10, pickNewOffset: 2, resetPosition: 4,
            stayInOffsetMin: 1, stayInOffsetMax: 1
        )
        #expect(HeadTrackingCore.glance(at: 1, seed: 9, timing: timing) == .forward)
        #expect(HeadTrackingCore.glance(at: 3.5, seed: 9, timing: timing) == .forward)
        let glance = HeadTrackingCore.glance(at: 2.5, seed: 9, timing: timing)
        for angle in [glance.yaw, glance.pitch] {
            let degrees = abs(angle) * 180 / .pi
            #expect(degrees >= 5 - 0.001 && degrees <= 10 + 0.001)
        }
        #expect(HeadTrackingCore.glance(at: 2.5, seed: 9, timing: timing) == glance)
    }

    @Test func theSettingsComeFromTheGame() throws {
        let store = try GameSettingFixture.store([
            "fAIHeadTrackDialogueOffsetRandomValue": .float(6),
            "fAIHeadTrackOffsetRandomValueMax": .float(4),
            "fAIHoldDefaultHeadTrackTimer": .float(8),
            "bDisableHeadTracking": .boolean(true)
        ])
        let settings = HeadTrackingSettings.resolve(store: store)
        #expect(!settings.ini.isDisabled, "an INI name in a plugin changes nothing")
        #expect(settings.holdDefault == 8)
        #expect(settings.dialogue.offsetMin == 6 && settings.dialogue.offsetMax == 6)
        #expect(settings.idle.offsetMin == 0 && settings.idle.offsetMax == 4)
        #expect(settings.stayOnScript == 20, "a missing setting keeps the vanilla value")
    }

    @Test func theNeckAndHeadTurnAndTheBodyStays() {
        let bones = SkeletonBoneIndex(names: ["Root", "NPC Neck [Neck]", "NPC Head [Head]", "Eye"])
        func at(_ z: Float) -> float4x4 {
            var matrix = matrix_identity_float4x4
            matrix.columns.3 = SIMD4(0, 0, z, 1)
            return matrix
        }
        var eye = matrix_identity_float4x4
        eye.columns.3 = SIMD4(0, 10, 130, 1)
        let pose = SkeletonPose(bones: bones, matrices: [at(0), at(100), at(110), eye])
        let turned = HeadTrackingCore.apply(
            HeadLook(yaw: .pi / 2, pitch: 0), to: pose, parents: [-1, 0, 1, 2]
        )
        #expect(turned.matrices[0] == pose.matrices[0])
        // The eye sat 10 units ahead of the head; a quarter turn left moves it to -X.
        let moved = turned.matrices[3].columns.3
        #expect(abs(moved.x + 10) < 0.001)
        #expect(abs(moved.y) < 0.001)
        #expect(abs(moved.z - 130) < 0.001)
    }

    @Test func rollTiltsAroundTheForwardAxis() {
        let bones = SkeletonBoneIndex(names: ["NPC Neck [Neck]", "NPC Head [Head]", "Eye"])
        func at(_ y: Float, _ z: Float) -> float4x4 {
            var matrix = matrix_identity_float4x4
            matrix.columns.3 = SIMD4(0, y, z, 1)
            return matrix
        }
        let pose = SkeletonPose(bones: bones, matrices: [at(0, 100), at(0, 110), at(10, 130)])
        let look = HeadLook(yaw: 0, pitch: 0).adding(LipHeadMotion(pitch: 0, roll: 0.3, yaw: 0))
        let turned = HeadTrackingCore.apply(look, to: pose, parents: [-1, 0, 1])
        let moved = turned.matrices[2].columns.3
        #expect(abs(moved.y - 10) < 0.001)
        #expect(abs(moved.x) > 1)
        let head = turned.matrices[1].columns.3
        #expect(abs(simd_distance(moved, head) - simd_length(SIMD2<Float>(10, 20))) < 0.001)
    }

    @Test func aSkeletonWithoutTheBonesIsUnchanged() {
        let pose = SkeletonPose(
            bones: SkeletonBoneIndex(names: ["Horse Head"]), matrices: [matrix_identity_float4x4]
        )
        let turned = HeadTrackingCore.apply(HeadLook(yaw: 1, pitch: 0), to: pose, parents: [-1])
        #expect(turned.matrices == pose.matrices)
    }
}
