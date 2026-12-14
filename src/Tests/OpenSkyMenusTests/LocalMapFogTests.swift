// The local map's fog: 256-unit squares, the reveal radius, interior blocks, the fully
// seen mark, and the smooth vertex grid the renderer draws.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyWorldInterface
import Testing

struct LocalMapFogTests {
    private static let home = LocalMapFogUnit(cell: .exterior(CellCoordinate(x: 0, y: 0)))

    /// At the cell's centre, corners within 1024 units are the 9 by 9 square around it,
    /// less the corners of that square that lie past the radius.
    @Test
    func squaresWithinTheRadiusOfTheirCornerAreRevealed() {
        var fog = LocalMapFogState()
        let first = fog.reveal(Self.home, around: SIMD2(2048, 2048))
        #expect(first)
        #expect(fog.isSeen(Self.home, column: 8, row: 8))
        #expect(fog.isSeen(Self.home, column: 4, row: 8), "1024 away: on the radius")
        #expect(!fog.isSeen(Self.home, column: 3, row: 8))
        #expect(!fog.isSeen(Self.home, column: 4, row: 4), "1448 away")
        let again = fog.reveal(Self.home, around: SIMD2(2048, 2048))
        #expect(!again, "nothing new")
    }

    @Test
    func anExteriorCellWith248SquaresSeenIsKeptAsOneMark() {
        var fog = LocalMapFogState()
        for y in stride(from: Float(0), through: 4096, by: 512) {
            for x in stride(from: Float(0), through: 4096, by: 512) {
                fog.reveal(Self.home, around: SIMD2(x, y))
            }
        }
        #expect(fog.squares[Self.home] == nil)
        #expect(fog.fullySeen == [CellCoordinate(x: 0, y: 0)])
        #expect(fog.seenCount(Self.home) == 256)
    }

    /// Indoors block 0 covers 2048 to 6144; a point at 1000 lies in block -1.
    @Test
    func interiorsUseBlocksOffsetBy2048() {
        let interior = FormID(0x138C)
        let unit = LocalMapFogState.unit(at: SIMD2(1000, 3000), interior: interior)
        #expect(unit.block == SIMD2(-1, 0))
        #expect(unit.origin == SIMD2(-2048, 2048))
        let far = LocalMapFogState.unit(at: SIMD2(1e7, -1e7), interior: interior)
        #expect(far.block == SIMD2(127, -128))
    }

    @Test
    func theCheckVisitsNeighboursWithinTheRadiusOrAllNineWhenTurned() {
        let centre = LocalMapFogRule.units(
            around: SIMD2(2048, 2048),
            interior: nil,
            turnedNorth: false
        )
        #expect(centre.count == 1)
        let corner = LocalMapFogRule.units(
            around: SIMD2(100, 4000),
            interior: nil,
            turnedNorth: false
        )
        #expect(corner.count == 4)
        let turned = LocalMapFogRule.units(
            around: SIMD2(4000, 4000), interior: FormID(0x138C), turnedNorth: true
        )
        #expect(turned.count == 9)
        #expect(LocalMapFogRule.snapped(SIMD2(-1, 300)) == SIMD2(-1, 1))
    }

    /// A vertex fades by a quarter for each seen square that touches it.
    @Test
    func theFogGridFadesEachVertexByItsSeenSquares() {
        var fog = LocalMapFogState()
        fog.reveal(Self.home, around: SIMD2(2048, 2048))
        let camera = LocalMapCamera(
            bounds: (min: SIMD3(0, 0, 0), max: SIMD3(4096, 4096, 10)), interior: false,
            player: SIMD3(2048, 2048, 0)
        )
        let grid = LocalMapFogMesh.grid(fog, camera: camera, interior: nil)
        #expect(grid.columns == 17 && grid.rows == 17)
        #expect(grid.alphas[8 * 17 + 8] == 0)
        #expect(grid.alphas[0] == 255)
        #expect(LocalMapFogGrid.alpha(seen: 1) == 191)
        #expect(LocalMapFogGrid.alpha(seen: 2) == 127)
    }
}
