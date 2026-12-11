// A tree's leaf and bone values reach the shader as float4s
// (docs/rendering/trees.md#the-games-tree-motion).

import OpenSkyRendering
import Testing

struct TreeMotionTests {
    private let pine = TreeMotion(leafAmplitude: 4.5, leafFrequency: 1.75)

    @Test func aWindWeightedShapeGetsTheTreeClockAndLeafValues() {
        #expect(TreeMotion.uniform(pine, windWeighted: true) == SIMD4(1, 0, 4.5, 1.75))
    }

    @Test func aShapeWithoutWeightsStandsStill() {
        #expect(TreeMotion.uniform(pine, windWeighted: false) == .zero)
    }

    @Test func leavesWithoutATreeRecordGetAFixedOffset() {
        #expect(TreeMotion.uniform(nil, windWeighted: true) == SIMD4(0, 0, 1, 1))
        #expect(TreeMotion.uniform(nil, windWeighted: false) == .zero)
    }

    @Test func aSkinnedTreeTurnsItsBonesByItsAmplitudes() {
        let tree = TreeMotion(
            leafAmplitude: 4.5, leafFrequency: 1.75,
            boneAmplitude: SIMD3(0.135, 0.18, 0.153), boneFrequency: SIMD3(2, 2, 1.6)
        )
        let bones = TreeMotion.boneUniforms(tree, skinned: true)
        #expect(bones.amplitude == SIMD4(0.135, 0.18, 0.153, 1))
        #expect(bones.frequency == SIMD4(2, 2, 1.6, 0))
        #expect(TreeMotion.boneUniforms(tree, skinned: false).amplitude == .zero)
    }

    @Test func aTreeWithoutBoneAmplitudesKeepsItsBonesStill() {
        #expect(TreeMotion.boneUniforms(pine, skinned: true).amplitude == .zero)
    }
}
