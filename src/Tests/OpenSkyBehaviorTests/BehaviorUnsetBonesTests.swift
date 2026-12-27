// The bones no generator set take no share of a blend
// (docs/skyrim/animation/behavior-runtime.md#bones-nobody-sets).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import simd
import Testing

struct BehaviorUnsetBonesTests {
    /// A pose of three bones at `x`, where only `set` were set by a generator.
    private static func pose(_ x: Float, set: [Int]) -> BehaviorPose {
        let samples = set.map { BehaviorFixture.sample(bone: $0, x: x) }
        var pose = BehaviorPose(bones: BehaviorPoseMath.applying(
            samples, to: BehaviorFixture.skeleton().referencePose
        ))
        pose.unset = .missing(from: samples, count: pose.bones.count)
        return pose
    }

    /// In a transition a bone that one side set stays at that side, with no fade.
    @Test func aBoneOnlyOneSideSetKeepsThatSide() {
        let blended = BehaviorPoseMath.blend(
            Self.pose(10, set: [0, 1]), Self.pose(20, set: [0, 2]), weight: 0.5
        )
        #expect(blended.bones.map(\.translation.x) == [15, 10, 20])
        #expect(blended.unset == BehaviorUnsetBones())
    }

    @Test func aBoneNoSideSetStaysUnset() {
        let blended = BehaviorPoseMath.blend(
            Self.pose(10, set: [0]), Self.pose(20, set: [0]), weight: 0.5
        )
        #expect((0 ..< 3).map(blended.unset.contains) == [false, true, true])
    }

    @Test func aMixedInBoneTakesTheSideThatSetIt() {
        var pose = Self.pose(10, set: [0, 1])
        let other = Self.pose(20, set: [1, 2])
        for bone in 0 ..< 4 {
            pose.mix(bone: bone, of: other, weight: 0.5)
        }
        #expect(pose.bones.map(\.translation.x) == [10, 15, 20])
        #expect(!pose.unset.contains(2))
    }

    /// A modifier that moves a bone sets it.
    @Test func aMovedBoneCountsAsSet() {
        let before = Self.pose(10, set: [0])
        var after = before
        after.bones[1] = BehaviorFixture.bonePose(translation: SIMD3(5, 10, 0))
        after.setBones(movedFrom: before)
        #expect((0 ..< 3).map(after.unset.contains) == [false, false, true])
    }
}
