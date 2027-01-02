// Bones that hang from another model join the pose of every skeleton the actor is drawn with.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsCore
import simd
import Testing

struct HungBonesTests {
    private static let place = MatrixMath.translation(SIMD3(-50, 163, 13))

    @Test func aHungBoneJoinsThePoseAndOneIndexIsKept() {
        let bones = HungBones()
        let index = SkeletonBoneIndex(names: ["HorseSpine2"])
        let pose = SkeletonPose(bones: index, matrices: [matrix_identity_float4x4])
        #expect(bones.adding(to: pose).bones === index)

        bones.hang(["HarnessLeftBone": Self.place])
        let posed = bones.adding(to: pose)
        #expect(posed.named["HarnessLeftBone"] == Self.place)
        #expect(posed.named["HorseSpine2"] == matrix_identity_float4x4)
        #expect(bones.adding(to: pose).bones === posed.bones)
    }

    @Test func aRebuiltBodyKeepsTheBones() {
        let old = HungBones()
        old.hang(["HarnessLeftBone": Self.place])
        let rebuilt = HungBones()
        rebuilt.take(from: old)
        let pose = SkeletonPose(bones: SkeletonBoneIndex(names: []), matrices: [])
        #expect(rebuilt.adding(to: pose).named == ["HarnessLeftBone": Self.place])
    }
}
