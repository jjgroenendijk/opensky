// A multi-bound moves and scales with its node, and turns only by steps of 90 degrees
// (docs/skyrim/formats/nif.md#multi-bounds).

import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct MeshMultiBoundTests {
    private let bound = MeshMultiBound(
        node: MatrixMath.translation([100, 0, 0]), center: [10, 0, 0], halfSize: [4, 2, 1]
    )

    private func box(degrees: Float, scale: Float = 1) -> ModelBounds {
        bound.box(placedBy: MatrixMath.placement(
            position: [0, 0, 50], rotation: [0, 0, degrees * .pi / 180], scale: scale
        ))
    }

    private func halfSize(_ box: ModelBounds) -> SIMD3<Float> {
        (box.max - box.min) / 2
    }

    @Test func theBoxMovesAndScalesWithItsNode() {
        let box = box(degrees: 0, scale: 2)
        #expect(simd_distance((box.min + box.max) / 2, [220, 0, 50]) < 1e-3)
        #expect(simd_distance(halfSize(box), [8, 4, 2]) < 1e-3)
    }

    @Test(arguments: [
        (90, SIMD3(2, 4, 1)), (180, SIMD3(4, 2, 1)), (45, SIMD3(4, 2, 1))
    ] as [(Float, SIMD3<Float>)])
    func onlyAQuarterTurnSwapsTheAxes(degrees: Float, expected: SIMD3<Float>) {
        let turned = box(degrees: degrees)
        #expect(simd_distance(halfSize(turned), expected) < 1e-3)
        #expect(abs(simd_length((turned.min + turned.max) / 2 - [0, 0, 50]) - 110) < 1e-3)
    }
}
