// A destruction stage's explosion without a blast node: a random offset from the centre of
// the model's bounding sphere (docs/skyrim/scripting/papyrus-destruction.md#blast-nodes).

@testable import OpenSkyCombat
import OpenSkyFormatsCore
import simd
import Testing

struct StageBlastPlacementTests {
    @Test(arguments: [
        ([0, 1, 0.5], SIMD3(-40, 40, -20)), ([0.5, 0.75, 0], SIMD3(0, 20, 0))
    ] as [([Float], SIMD3<Float>)])
    func eachAxisMovesAloneAndNeverUp(draws: [Float], offset: SIMD3<Float>) {
        var draws = draws
        let centre = SIMD3<Float>(100, 0, 5)
        let position = StageBlastPlacement.position(
            in: BoundingSphere(center: centre, radius: 40), random: { draws.removeFirst() }
        )
        #expect(simd_distance(position, centre + offset) < 1e-4)
    }
}
