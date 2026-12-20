// A tree's leaf and bone values reach the shader as float4s
// (docs/skyrim/world/trees.md#the-games-tree-motion).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyRendering
import simd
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

    /// TREE `CNAM` holds 12 floats. The game replaces the stored bone values (the not-finite
    /// one, the 9s) with ones from the branch flexibility: 3.25 gives back 0.13 and frequency
    /// 1.625, as on `TreePineForestSnowL03`. Ten clamps to 0.4 and 5.
    @Test(arguments: [
        (Float(3.25), SIMD3<Float>(0.0975, 0.13, 0.1105), SIMD3<Float>(1.625, 1.625, 1.3)),
        (10, SIMD3(0.3, 0.4, 0.34), SIMD3(5, 5, 4))
    ])
    func aTreeRecordDerivesItsBoneValues(
        branch: Float, amplitude: SIMD3<Float>, frequency: SIMD3<Float>
    ) throws {
        var cnam = Data()
        let values: [Float] = [1, branch, 9, .nan, 9, 9, 9, 9, 9, 1, 4.5, 1.75]
        for value in values {
            cnam.appendFloat32(value)
        }
        let record = ESMFixture.record("TREE", formID: 0x42, data: ESMFixture.field("CNAM", cnam))
        let base = try ModelBase(record: ESMFixture.parseRecord(record), localized: false)
        let motion = try TreeMotion(#require(base.details.treeData))
        #expect(motion.leafAmplitude == 4.5)
        #expect(motion.leafFrequency == 1.75)
        #expect(simd_distance(motion.boneAmplitude, amplitude) < 1.0e-5)
        #expect(simd_distance(motion.boneFrequency, frequency) < 1.0e-5)
    }
}
