// A tree's skin drawn in its bones' pose. Rule: docs/skyrim/formats/nif-skinning.md.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFTreeSkinPoseTests {
    private static let positions = [
        SIMD3<Float>(0, 0, 0), SIMD3<Float>(100, 0, 0), SIMD3<Float>(0, 100, 0)
    ]

    /// The bone node stands at x = 10, while the bind data puts it at x = 30.
    private func model(rootType: String) throws -> Model {
        var root = NIFFixture.niNode(children: [1, 2])
        if rootType == "BSTreeNode" {
            // One fixed bone, block 6, then the moving bones: blocks 7 and 1.
            for value in [1, 6, 2, 7, 1] as [UInt32] {
                root.appendUInt32(value)
            }
        }
        let blocks: [NIFFixture.Block] = [
            .init(rootType, root),
            .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(
                translation: SIMD3(10, 0, 0)
            ))),
            .init("BSTriShape", NIFFixture.bsTriShape(
                skinRef: 3, shaderPropertyRef: 6, attributes: 0x43, strideDwords: 8
            )),
            .init("NiSkinInstance", NIFFixture.skinInstance(
                dataRef: 4, partitionRef: 5, skeletonRootRef: 0, boneRefs: [1]
            )),
            .init("NiSkinData", NIFFixture.skinData(
                boneTransforms: [NIFFixture.niTransform(translation: SIMD3(-30, 0, 0))],
                vertexWeights: [[]]
            )),
            .init("NiSkinPartition", NIFFixture.skinPartition(
                vertexRecords: Self.positions.map { NIFFixture.skinnedVertex(position: $0) },
                triangles: [0, 1, 2],
                bonePalette: [0],
                skin: (
                    Array(repeating: SIMD4(1, 0, 0, 0), count: 3),
                    Array(repeating: .zero, count: 3)
                )
            )),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]
        return try NIFFile(data: NIFFixture.file(blocks: blocks)).model()
    }

    @Test func treeDrawsItsBonePoseOverItsBindData() throws {
        let mesh = try #require(try model(rootType: "BSTreeNode").meshes.first)
        let skinning = try #require(mesh.skinning)

        #expect(mesh.positions == Self.positions.map { $0 - SIMD3(20, 0, 0) })
        #expect(simd_distance(skinning.bindPoseMatrices[0].columns.3, SIMD4(0, 0, 0, 1)) < 1e-5)
    }

    /// The skin's only bone is the second of the tree's two moving bones.
    @Test func treeBonesKnowTheirPlaceInTheListOfMovingBones() throws {
        let skinning = try #require(try model(rootType: "BSTreeNode").meshes.first?.skinning)

        #expect(skinning.treeBones == MeshTreeBones(ranks: [1], movingCount: 2))
        #expect(skinning.treeBoneLink(of: 0) == 4096 * 2)
    }

    @Test func aBoneOutsideTheMovingListHasNoRank() {
        let bones = NIFFile.Flattener.treeBones(boneRefs: [4, -1, 9], moving: [9, 5, 9])
        #expect(bones == MeshTreeBones(ranks: [-1, -1, 0], movingCount: 3))
    }

    @Test func aBoneLinkHoldsTheParentAndTheRank() throws {
        var skinning = try #require(try model(rootType: "NiNode").meshes.first?.skinning)
        #expect(skinning.treeBones == nil)
        skinning.boneParents = [-1, 0, 1]
        skinning.treeBones = MeshTreeBones(ranks: [-1, 0, 2], movingCount: 3)
        #expect((0 ..< 4).map(skinning.treeBoneLink) == [0, 4096 + 1, 4096 * 3 + 2, 0])
    }

    @Test func otherRootKeepsTheStoredPositions() throws {
        let mesh = try #require(try model(rootType: "NiNode").meshes.first)

        #expect(mesh.positions == Self.positions)
    }
}

/// A tree bone follows the nearest bone above it, so a branch moves with its trunk.
@Suite(.tags(.parser))
struct NIFTreeBoneParentTests {
    @Test func eachBoneNamesItsNearestBoneAncestor() {
        // Blocks: 1 trunk, 2 a plain node under it, 3 a branch under 2, 4 a twig under 3,
        // 9 a bone with no bone above it.
        let parents = [1: 0, 2: 1, 3: 2, 4: 3, 9: 0]
        let result = NIFFile.Flattener.boneParents(boneRefs: [4, 1, 3, 9], parents: parents)
        #expect(result == [2, -1, 1, -1])
    }

    @Test func aBoneListedTwiceIsFoundAtItsFirstIndex() {
        let result = NIFFile.Flattener.boneParents(
            boneRefs: [1, 1, 2, -1], parents: [2: 1, 1: 0]
        )
        #expect(result == [-1, -1, 0, -1])
    }
}
