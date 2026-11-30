// The stored maximum height under a point, from the resident cell that holds it.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyRendering
import Testing

struct CellSceneCompositionMaxHeightTests {
    /// Offset 100; the square in column 1, row 2 holds byte 3.
    private static func heights() throws -> CellMaxHeights {
        var bytes = Data(count: 1024)
        bytes[1 * 32 + 2] = 3
        return try CellMaxHeights(data: ESMFixture.f32(100) + bytes)
    }

    private static func scene(_ heights: CellMaxHeights?) -> CellScene {
        var scene = CellScene(
            renderScene: RenderScene(instances: []),
            summary: CellLoadSummary(
                cellName: "test", gridX: -1, gridY: 0, totalRefCount: 0, drawnRefCount: 0,
                unsupportedBaseSkipCount: 0, markerSkipCount: 0, modelFailureSkipCount: 0,
                malformedRefSkipCount: 0, modelCount: 0, textureCount: 0, missingTextureCount: 0
            ),
            bounds: nil
        )
        scene.maxHeights = heights
        return scene
    }

    @Test func aPointReadsTheSquareOfItsOwnCell() throws {
        var composition = CellSceneComposition()
        _ = try composition.setCell(Self.scene(Self.heights()), at: CellCoordinate(x: -1, y: 0))
        #expect(composition.maxHeight(at: SIMD2(-4096 + 200, 300)) == Float(100 + 3 * 128))
        #expect(composition.maxHeight(at: SIMD2(-4096 + 10, 10)) == 100)
        #expect(composition.maxHeight(at: SIMD2(200, 300)) == nil)
    }

    @Test func aCellWithoutHeightsReadsNothing() {
        var composition = CellSceneComposition()
        _ = composition.setCell(Self.scene(nil), at: CellCoordinate(x: 0, y: 0))
        #expect(composition.maxHeight(at: SIMD2(10, 10)) == nil)
    }
}
