// A clip keeps its newest sampled pose, which every reader of one frame shares.

@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyWorldInterface
import simd
import Testing

struct ActorAnimationClipPoseTests {
    private static func clip() throws -> ActorAnimationClip {
        let clip = try BehaviorFixture.splineClip(boneIndex: 0)
        return ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: clip.animation, binding: clip.binding
        )
    }

    /// Reads at mixed times answer as a clip that was never read before.
    @Test func eachTimeGivesItsOwnPose() throws {
        let clip = try Self.clip()
        let half = clip.animation.duration / 2
        for time in [0, half, half, 0, half] {
            let fresh = try Self.clip()
            let pose = try #require(clip.worldPose(at: time))
            #expect(try pose.matrices == #require(fresh.worldPose(at: time)).matrices)
            #expect(clip.namedWorldTransforms(at: time) == pose.named)
            #expect(clip.orderedWorldTransforms(at: time) == pose.matrices)
        }
    }

    /// A repeated name poses as its first bone.
    @Test func aRepeatedNameMapsToItsFirstBone() {
        let bones = SkeletonBoneIndex(names: ["Root", "Hand", "Root", "hand"])
        #expect(bones.firstIndices == [0, 1, 0, 3])
        #expect(bones.firstIndices == bones.names.map { bones.index(of: $0) })
    }
}
