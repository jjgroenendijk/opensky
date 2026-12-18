// A bone's frames and the range of each axis, as `openskycli animation --bone` prints them.
// Synthetic frames, and a track read from the synthetic spline clip.

import Foundation
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct HKABoneTrackTests {
    private static func frame(
        _ time: Float, z: Float, yaw: Float = 0, pitch: Float = 0, roll: Float = 0
    ) -> HKABoneTrackFrame {
        let radians = Float.pi / 180
        let rotation = simd_quatf(angle: yaw * radians, axis: SIMD3(0, 0, 1))
            * simd_quatf(angle: pitch * radians, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: roll * radians, axis: SIMD3(0, 1, 0))
        return HKABoneTrackFrame(time: time, translation: SIMD3(0, 1, z), rotation: rotation)
    }

    @Test func splitsARotationIntoYawPitchAndRoll() {
        let angles = Self.frame(0, z: 0, yaw: 30, pitch: -10, roll: 5).yawPitchRollDegrees
        #expect(abs(angles.x - 30) < 0.01)
        #expect(abs(angles.y + 10) < 0.01)
        #expect(abs(angles.z - 5) < 0.01)
    }

    @Test func givesTheRangeOfEachAxis() throws {
        let track = HKABoneTrack(boneIndex: 4, frames: [
            Self.frame(0, z: 100, pitch: 0, roll: -1.9),
            Self.frame(1, z: 100.75, pitch: -2.8, roll: 2.3),
            Self.frame(2, z: 100.25, pitch: -1, roll: 0)
        ])
        let height = try #require(track.translationRanges.last)
        #expect(abs(height.span - 0.75) < 0.0001)
        let rotation = track.rotationRanges
        #expect(rotation.count == 3)
        #expect(abs(rotation[1].minimum + 2.8) < 0.01)
        #expect(abs(rotation[2].span - 4.2) < 0.01)
    }

    @Test func unwrapsAYawThatTurnsPastHalfACircle() {
        let track = HKABoneTrack(boneIndex: 0, frames: [
            Self.frame(0, z: 0, yaw: 170), Self.frame(1, z: 0, yaw: -170)
        ])
        let yaw = track.rotationRanges[0]
        #expect(abs(yaw.span - 20) < 0.01)
    }

    @Test func emptyTrackHasNoRanges() {
        let track = HKABoneTrack(boneIndex: 0, frames: [])
        #expect(track.translationRanges.isEmpty)
        #expect(track.rotationRanges.isEmpty)
    }

    @Test func aPitchOfNinetyDegreesPutsTheWholeTurnInTheYaw() {
        let angles = Self.frame(0, z: 0, yaw: 40, pitch: 90).yawPitchRollDegrees
        #expect(abs(angles.y - 90) < 0.1, "asin loses precision next to 1")
        #expect(abs(angles.x - 40) < 0.01)
        #expect(angles.z == 0)
    }

    @Test func readsTheBoneTheBindingNamesAtEveryStoredFrame() throws {
        let animations = try HKASplineCompressedAnimation.animations(
            in: HKXFile(data: HKASplineAnimationFixture().build())
        )
        let animation = try #require(animations.first)
        let binding = HKAAnimationBinding(
            originalSkeletonName: nil, animationTarget: nil,
            transformTrackToBoneIndices: [7], floatTrackToSlotIndices: [], blendHint: 0
        )
        let times = animation.frameTimes
        #expect(times.count == animation.frameCount)
        #expect(times.first == 0)
        #expect(times.last == animation.duration)

        let track = try #require(try animation.track(ofBone: 7, binding: binding))
        #expect(track.boneIndex == 7)
        #expect(track.frames.count == animation.frameCount)
        #expect(abs((track.frames.last?.translation.x ?? 0) - 30) < 0.001)
        #expect(try animation.track(ofBone: 3, binding: binding) == nil)
    }
}
