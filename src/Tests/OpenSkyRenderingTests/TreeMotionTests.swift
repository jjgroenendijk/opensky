// A tree's leaf values reach the shader as one float4 (docs/rendering/trees.md#leaves).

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
}
