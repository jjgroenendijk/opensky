// Each step of the ambient occlusion, run alone on hand-made textures
// (docs/skyrim/rendering/ambient-occlusion.md#the-games-occlusion-steps). Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: OffscreenRendererFixture.hasMetal4Device)
)
@MainActor
struct AmbientOcclusionKernelTests {
    private let bench: OcclusionBench

    init() throws {
        bench = try OcclusionBench()
    }

    // MARK: - The blend with last frame

    /// Raw 0.5 over a history of 0.7: only the value term, 1 - 0.3 x 0.2, is below 1.
    @Test func aStillPixelKeepsMostOfItsHistory() throws {
        let blended = try bench.blend(raw: { _, _ in 0.5 }, history: { _, _ in 0.7 })
        #expect(abs(blended[8, 8] - 0.688) < 0.01)
    }

    @Test func theFirstFrameHasNoHistory() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 }, history: { _, _ in 0.7 }, holdsHistory: false
        )
        #expect(abs(blended[8, 8] - 0.5) < 0.01)
    }

    /// The whole screen moves 4 of 16 pixels, so nothing cuts the weight.
    @Test func aMovingPixelReadsWhereItWas() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 }, motion: { _, _ in SIMD2(0.25, 0) },
            history: { column, _ in column == 9 ? 0.7 : 0.5 }
        )
        #expect(abs(blended[5, 8] - 0.688) < 0.01)
        #expect(abs(blended[9, 8] - 0.5) < 0.01)
    }

    /// The place ahead stands still, so the motion term falls to its floor of 0.2.
    @Test func theEdgeOfAMovingThingDropsItsHistory() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 },
            motion: { column, _ in column < 8 ? SIMD2(0.1, 0) : .zero },
            history: { _, _ in 0.7 }
        )
        #expect(abs(blended[7, 8] - 0.5376) < 0.01)
        #expect(abs(blended[2, 8] - 0.688) < 0.01)
    }

    @Test func aStillPixelComparesWithTheTopLeftCorner() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 },
            motion: { column, row in column < 2 && row < 2 ? SIMD2(0.1, 0) : .zero },
            history: { _, _ in 0.7 }
        )
        #expect(abs(blended[8, 8] - 0.5376) < 0.01)
    }

    @Test func aPlaceOffTheScreenReadsTheEdge() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 }, motion: { _, _ in SIMD2(2, 0) },
            history: { column, _ in column == 15 ? 0.7 : 0.5 }
        )
        #expect(abs(blended[4, 8] - 0.688) < 0.01)
    }

    /// 35 units at 700 is 0.005 of the 7,000 range, where the depth term reaches 0.
    @Test func anotherSurfaceKeepsNoHistory() throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 }, history: { _, _ in 0.7 }, historyDepth: 740
        )
        #expect(abs(blended[8, 8] - 0.5) < 0.01)
    }

    @Test(arguments: [(Float(6900), Float(0.5)), (7100, 1)])
    func occlusionStopsAt7000Units(depth: Float, expected: Float) throws {
        let blended = try bench.blend(
            raw: { _, _ in 0.5 }, depth: { _, _ in depth }, history: { _, _ in 0.7 },
            holdsHistory: false
        )
        #expect(abs(blended[8, 8] - expected) < 0.01)
    }

    // MARK: - The average inside a block

    private static func corner(_ column: Int, _ row: Int) -> Float {
        0.2 + 0.2 * Float(column & 1) + 0.4 * Float(row & 1)
    }

    @Test func aFlatBlockAverages() throws {
        let blended = try bench.blend(
            raw: Self.corner, history: { _, _ in 0 }, holdsHistory: false
        )
        for (column, row) in [(8, 8), (9, 8), (8, 9), (9, 9)] {
            #expect(abs(blended[column, row] - 0.5) < 0.01)
        }
    }

    @Test func anEdgeInsideABlockStopsTheAverageAcross() throws {
        let blended = try bench.blend(
            raw: Self.corner, depth: { column, _ in column & 1 == 0 ? 700 : 701 },
            history: { _, _ in 0 }, holdsHistory: false
        )
        #expect(abs(blended[8, 8] - 0.4) < 0.01)
        #expect(abs(blended[8, 9] - 0.4) < 0.01)
        #expect(abs(blended[9, 8] - 0.6) < 0.01)
        #expect(abs(blended[9, 9] - 0.6) < 0.01)
    }

    // MARK: - The taps

    @Test func aFlatWallIsNotDarkened() throws {
        let traced = try bench.trace(depth: { _, _ in 300 })
        #expect(traced.texels.allSatisfy { $0 > 0.999 })
    }

    @Test func aBlockInFrontDarkensUntilItIsNearerThanTheArms() throws {
        let scene: (Int, Int) -> Float = { column, _ in column < 32 ? 200 : 300 }
        // The five taps of one pixel may all miss the block, so any pixel beside it counts.
        #expect(try bench.trace(depth: scene).texels.contains { $0 < 0.98 })
        // Every tap on the block is nearer than the limit, so none of them counts.
        let limited = try bench.trace(depth: scene, nearestTap: 250)
        #expect((32 ..< 64).allSatisfy { limited[$0, 32] > 0.999 })
    }

    /// A step 60 units high darkens the wall behind it up to 7,000 units from the camera.
    @Test(arguments: [(Float(6990), true), (7010, false)])
    func theOcclusionEndsAtSevenThousandUnits(distance: Float, darkens: Bool) throws {
        let traced = try bench.trace(
            depth: { column, _ in column < 32 ? distance - 60 : distance }, zoom: 10
        )
        let darkest = (32 ..< 40).flatMap { column in
            (8 ..< 56).map { traced[column, $0] }
        }.min() ?? 1
        #expect((darkest < 0.99) == darkens, "darkest \(darkest)")
    }

    @Test func theTapsTurnEachFrameOnlyNearTheCamera() throws {
        let near: (Int, Int) -> Float = { column, _ in column < 32 ? 500 : 600 }
        #expect(
            try bench.trace(depth: near, frame: 1).texels
                != bench.trace(depth: near, frame: 2).texels
        )
        let far: (Int, Int) -> Float = { column, _ in column < 32 ? 3900 : 4000 }
        let first = try bench.trace(depth: far, frame: 1)
        #expect(first.texels.contains { $0 < 0.98 }, "the far block darkens nothing")
        #expect(try first.texels == bench.trace(depth: far, frame: 2).texels)
    }

    // MARK: - The blur

    @Test func theBlurMixesOneSurfaceAndStopsAtAnother() throws {
        let step: (Int, Int) -> Float = { column, _ in column < 8 ? 0.2 : 0.8 }
        let flat = try bench.blurAcross(value: step, depth: { _, _ in 700 })
        #expect(flat[7, 8] > 0.35)
        #expect(flat[7, 8] < 0.65)
        let split = try bench.blurAcross(
            value: step,
            depth: { column, _ in column < 8 ? 700 : 710 }
        )
        #expect(abs(split[7, 8] - 0.2) < 0.01)
        #expect(abs(split[8, 8] - 0.8) < 0.01)
    }
}
