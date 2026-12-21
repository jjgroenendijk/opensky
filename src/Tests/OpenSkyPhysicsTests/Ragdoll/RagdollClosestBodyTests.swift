// The hit body closest to a point: by shape, first on a tie, and only bodies with a part
// (docs/skyrim/formats/body-parts.md#which-part-a-hit-strikes).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct RagdollClosestBodyTests {
    /// Twice the bind pose, which moves the bodies 24 units apart.
    private static let pose = (0 ..< 3).map {
        MatrixMath.translation(SIMD3(Float($0) * 48, 0, 0))
    }

    private static func closest(to point: SIMD3<Float>, parts: [UInt8?]) -> String? {
        RagdollFixture.definition(boneCount: 3, joints: [], parts: parts).closestBone(
            to: point, animatedBoneMatrices: pose,
            actorToWorld: MatrixMath.translation(SIMD3(100, 0, 0))
        )?.boneName
    }

    @Test func theClosestShapeWinsAndTheFirstOneOnATie() {
        #expect(Self.closest(to: SIMD3(130, 0, 20), parts: [1, 2, 3]) == "Bone1")
        #expect(Self.closest(to: SIMD3(112, 0, 20), parts: [1, 2, 3]) == "Bone0")
        #expect(Self.closest(to: SIMD3(9000, 0, 0), parts: [1, 2, 3]) == "Bone2")
    }

    @Test func aBodyWithoutAPartNumberIsLeftOut() {
        #expect(Self.closest(to: SIMD3(124, 0, 20), parts: [1, 0, nil]) == "Bone0")
        #expect(Self.closest(to: SIMD3(124, 0, 20), parts: []) == nil)
    }

    @Test func aBoneThePoseLacksIsLeftOut() {
        let definition = RagdollFixture.definition(boneCount: 3, joints: [], parts: [1, 2, 3])
        #expect(definition.closestBone(
            to: SIMD3(9000, 0, 0), animatedBoneMatrices: [Self.pose[0]],
            actorToWorld: matrix_identity_float4x4
        )?.boneName == "Bone0")
    }

    @Test func theDistanceRunsToTheSurfaceOfACapsuleAndABox() throws {
        let capsule = DynamicCollisionVolume.radial(
            first: SIMD3(-10, 0, 0), second: SIMD3(10, 0, 0), radius: 2
        )
        #expect(capsule.distance(to: SIMD3(0, 0, 7)) == 5)
        #expect(capsule.distance(to: SIMD3(0, 0, 1)) == -1)
        let box = try #require(DynamicCollisionVolume.make(from: .box(halfExtents: [10, 10, 10])))
        #expect(abs(box.distance(to: SIMD3(0, 0, 15)) - 5) < 0.001)
        // Past a corner: 3, 4 and 12 off the faces give 13.
        #expect(abs(box.distance(to: SIMD3(13, 14, 22)) - 13) < 0.01)
        #expect(box.distance(to: SIMD3(0, 0, 8)) == -2)
    }
}
