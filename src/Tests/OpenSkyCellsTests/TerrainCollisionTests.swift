// The terrain as collision for loose bodies: the quads under a box, and a box dropped on
// bare ground that comes to rest on it instead of falling through.

@testable import OpenSkyCells
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyRenderCore
import simd
import Testing

struct TerrainCollisionTests {
    @Test
    func aBoxInsideOneQuadGetsThatQuadWoundUpward() throws {
        var heights = TerrainHeightFieldTests.heights(0)
        heights[TerrainMeshBuilder.gridDimension + 1] = 50
        let field = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0), heights: heights
        ))
        let quads = field.quads(from: SIMD2(10, 10), to: SIMD2(20, 20))
        let quad = try #require(quads.first)
        #expect(quads.count == 1)
        #expect(quad.corners == [
            SIMD3(0, 0, 0), SIMD3(128, 0, 0), SIMD3(128, 128, 50), SIMD3(0, 128, 0)
        ])
        let southWest = quad.corners[0]
        let up = simd_cross(quad.corners[1] - southWest, quad.corners[2] - southWest)
        #expect(up.z > 0)
    }

    @Test
    func aBoxOverTheCellEdgeGetsOnlyTheQuadsInside() throws {
        let field = try #require(TerrainHeightFieldTests.field(height: 0))
        #expect(field.quads(from: SIMD2(4000, 100), to: SIMD2(4200, 120)).count == 1)
        #expect(field.quads(from: SIMD2(-300, -300), to: SIMD2(-10, -10)).isEmpty)
        #expect(field.quads(from: SIMD2(4200, 100), to: SIMD2(4300, 120)).isEmpty)
    }

    @Test
    func aHiddenQuadrantStillGivesItsQuads() throws {
        let field = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: TerrainHeightFieldTests.heights(0),
            hiddenQuadrants: 1 << 3
        ))
        #expect(field.quads(from: SIMD2(3000, 3000), to: SIMD2(3010, 3010)).count == 1)
        #expect(field.quads(from: SIMD2(1000, 1000), to: SIMD2(1010, 1010)).count == 1)
    }

    @Test
    func theCompositionGivesTheQuadsOnBothSidesOfACellBorder() throws {
        let composition = try Self.composition(heights: [10, 20])
        let shapes = composition.terrainCollisionCandidates(overlapping: ModelBounds(
            min: SIMD3(4090, 100, 0), max: SIMD3(4100, 110, 30)
        ))
        #expect(shapes.count == 2)
        #expect(Set(shapes.map(\.bounds.min.z)) == [10, 20])
        let below = composition.terrainCollisionCandidates(overlapping: ModelBounds(
            min: SIMD3(4090, 100, -100), max: SIMD3(4100, 110, -50)
        ))
        #expect(below.isEmpty)
    }

    @Test
    func theLandHeightComesFromTheResidentCell() throws {
        let composition = try Self.composition(heights: [10, 20])
        #expect(composition.landHeight(at: SIMD2(100, 100)) == 10)
        #expect(composition.landHeight(at: SIMD2(4200, 100)) == 20)
        #expect(composition.landHeight(at: SIMD2(-100, 100)) == nil)
    }

    @Test
    func aBoxDroppedOnBareGroundRestsOnIt() throws {
        let composition = try Self.composition(heights: [500])
        let world = DynamicStepWorld(staticCandidates: { bounds in
            composition.terrainCollisionCandidates(overlapping: bounds)
        })
        var bodies = [DynamicBodyScene.cube(key: .generated(1), center: SIMD3(1000, 1000, 620))]

        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 400)

        #expect(bodies[0].isSleeping)
        #expect(bodies[0].position.z > 509)
        #expect(bodies[0].position.z < 513)
    }

    private static func composition(heights: [Float]) throws -> CellSceneComposition {
        var composition = CellSceneComposition()
        for (index, height) in heights.enumerated() {
            let coordinate = CellCoordinate(x: Int32(index), y: 0)
            let field = try #require(TerrainHeightFieldTests.field(
                coordinate: coordinate, height: height
            ))
            _ = composition.setCell(TerrainHeightFieldTests.cell(field: field), at: coordinate)
        }
        return composition
    }
}
