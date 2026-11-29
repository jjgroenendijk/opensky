// The `XRGD` and `XRGB` pose of a placed actor over a synthetic four-bone skeleton:
// a root, its first child, and two bodies under that child.

import OpenSkyFormatsCore
@testable import OpenSkyPhysics
import simd
import Testing

struct RagdollStoredPoseTests {
    /// Bone 1 is the root's first child; bones 3 and 2 carry bodies, in that pre-order
    /// only if children are walked in index order, so 2 comes first.
    private let parents = [-1, 0, 1, 1]
    private let animated = [
        matrix_identity_float4x4,
        MatrixMath.translation(SIMD3(0, 0, 50)),
        MatrixMath.translation(SIMD3(10, 0, 50)),
        MatrixMath.translation(SIMD3(-10, 0, 50))
    ]

    private func definition(parts: [UInt8?]) -> RagdollDefinition {
        let volume = DynamicCollisionVolume.radial(
            first: SIMD3(-1, 0, 0), second: SIMD3(1, 0, 0), radius: 1
        )
        let bones = [3, 2].enumerated().map { slot, bone in
            RagdollBoneDefinition(
                boneName: "Bone\(bone)", boneIndex: bone,
                body: DynamicBodyDefinition(volumes: [volume], mass: 1),
                bindBoneMatrix: animated[bone], bipedPart: parts[slot]
            )
        }
        return RagdollDefinition(bones: bones, joints: [])
    }

    private func origin(_ matrix: float4x4) -> SIMD3<Float> {
        SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
    }

    @Test func entriesPoseTheBodiesInPreOrderRelativeToTheirParent() throws {
        let pose = RagdollStoredPose(bones: [
            RagdollStoredBone(part: 2, position: SIMD3(0, 5, 0), rotation: .zero),
            RagdollStoredBone(part: 3, position: SIMD3(0, -5, 0), rotation: .zero)
        ], rootRotation: nil)
        let posed = try #require(pose.boneMatrices(
            animated: animated, parents: parents, definition: definition(parts: [3, 2])
        ))
        #expect(simd_distance(origin(posed[2]), SIMD3(0, 5, 50)) < 1e-4)
        #expect(simd_distance(origin(posed[3]), SIMD3(0, -5, 50)) < 1e-4)
    }

    @Test func theRootRotationTurnsTheRootsFirstChildFirst() throws {
        let pose = RagdollStoredPose(bones: [
            RagdollStoredBone(part: 2, position: SIMD3(10, 0, 0), rotation: .zero)
        ], rootRotation: SIMD3(0, 0, .pi / 2))
        let posed = try #require(pose.boneMatrices(
            animated: animated, parents: parents, definition: definition(parts: [3, 2])
        ))
        let expected = MatrixMath.rotationZ(radians: -.pi / 2) * SIMD4<Float>(10, 0, 0, 0)
        #expect(simd_distance(origin(posed[2]), SIMD3(expected.x, expected.y, 50)) < 1e-4)
        #expect(
            simd_distance(origin(posed[3]), SIMD3(0, 10, 50)) < 1e-4,
            "an unposed body turns too"
        )
    }

    @Test func aWrongPartStopsThePoseThere() throws {
        let pose = RagdollStoredPose(bones: [
            RagdollStoredBone(part: 2, position: SIMD3(0, 5, 0), rotation: .zero),
            RagdollStoredBone(part: 9, position: SIMD3(0, -5, 0), rotation: .zero)
        ], rootRotation: nil)
        let posed = try #require(pose.boneMatrices(
            animated: animated, parents: parents, definition: definition(parts: [3, 2])
        ))
        #expect(simd_distance(origin(posed[2]), SIMD3(0, 5, 50)) < 1e-4)
        #expect(simd_distance(origin(posed[3]), SIMD3(-10, 0, 50)) < 1e-4, "keeps the clip")
    }

    @Test func noEntryAppliesNothing() {
        let pose = RagdollStoredPose(bones: [], rootRotation: SIMD3(0, 0, 1))
        #expect(pose.boneMatrices(
            animated: animated, parents: parents, definition: definition(parts: [nil, nil])
        ) == nil)
    }

    @Test func aBodyWithoutAPartMatchesZero() throws {
        let pose = RagdollStoredPose(bones: [
            RagdollStoredBone(part: 0, position: SIMD3(0, 5, 0), rotation: .zero)
        ], rootRotation: nil)
        let posed = try #require(pose.boneMatrices(
            animated: animated, parents: parents, definition: definition(parts: [nil, nil])
        ))
        #expect(simd_distance(origin(posed[2]), SIMD3(0, 5, 50)) < 1e-4)
    }
}
