// The cell visibility data over the distant LOD tree
// (docs/skyrim/world/distant-lod.md#visibility-data).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyTerrain
import Testing

struct LODVisibilityTests {
    /// Tamriel's lodsettings: origin (-96, -96), 256 cells, levels 4 to 32.
    private static func tamriel() throws -> LODVisibilityTree {
        var data = Data()
        data.appendUInt16(UInt16(bitPattern: -96))
        data.appendUInt16(UInt16(bitPattern: -96))
        for value: UInt32 in [256, 4, 32] {
            data.appendUInt32(value)
        }
        return try LODVisibilityTree(settings: LODSettings(data: data))
    }

    private static func bits(_ nodes: Set<Int>, count: Int = 5461) -> LODVisibilityBits {
        var data = Data(count: (count + 31) / 32 * 4)
        for node in nodes {
            data[node / 8] |= 1 << UInt8(node % 8)
        }
        return LODVisibilityBits(data)
    }

    /// The page's numbering: the tree has 5461 nodes, and the exception nodes are the 16-cell
    /// block at (-48, 32), its child at (-48, 32), and the 4-cell block at (-44, 36).
    @Test func theTreeIsNumberedInPreOrder() throws {
        let tree = try Self.tamriel()
        #expect(tree.nodeCount(size: 256) == 5461)
        #expect(tree.path(level: 128, blockOrigin: CellCoordinate(x: -96, y: -96)) == [0, 1])
        #expect(tree.path(level: 16, blockOrigin: CellCoordinate(x: -48, y: 32))?.last == 1581)
        #expect(tree.path(level: 8, blockOrigin: CellCoordinate(x: -48, y: 32))?.last == 1582)
        #expect(tree.path(level: 4, blockOrigin: CellCoordinate(x: -44, y: 36))?.last == 1586)
        #expect(tree.path(level: 4, blockOrigin: CellCoordinate(x: -45, y: 36)) == nil)
        #expect(tree.path(level: 4, blockOrigin: CellCoordinate(x: 500, y: 0)) == nil)
    }

    /// Bits are little-endian 32-bit words; a bit past the end is not visible, no data sees all.
    @Test func bitsReadByWordAndEndInvisible() {
        let bits = Self.bits([0, 33], count: 64)
        #expect(bits.sees(0))
        #expect(!bits.sees(1))
        #expect(bits.sees(33))
        #expect(!bits.sees(64))
        #expect(LODVisibilityBits.all.sees(9999))
    }

    /// A block draws when the walk reaches it through the player's cell or a neighbour; land
    /// also needs the player's own bit.
    @Test func neighboursOpenTheWalkAndTheOwnCellShowsTheLand() throws {
        let tree = try Self.tamriel()
        let path = try #require(tree.path(level: 4, blockOrigin: CellCoordinate(x: 0, y: 0)))
        let neighbourSees = Self.bits(Set(path))
        let ownSeesParents = Self.bits(Set(path.dropLast()))
        let visibility = LODCellVisibility(
            tree: tree, cell: CellCoordinate(x: 10, y: 10), own: ownSeesParents,
            neighbours: [neighbourSees] + Array(repeating: Self.bits([]), count: 7)
        )
        #expect(visibility.draws(level: 4, blockOrigin: CellCoordinate(x: 0, y: 0), isLand: false))
        #expect(!visibility.draws(level: 4, blockOrigin: CellCoordinate(x: 0, y: 0), isLand: true))
        let blind = LODCellVisibility(
            tree: tree, cell: CellCoordinate(x: 10, y: 10), own: Self.bits([]),
            neighbours: Array(repeating: Self.bits([]), count: 8)
        )
        #expect(!blind.draws(level: 4, blockOrigin: CellCoordinate(x: 0, y: 0), isLand: false))
        let missing = LODCellVisibility(
            tree: tree, cell: CellCoordinate(x: 10, y: 10), own: Self.bits([]),
            neighbours: [.all] + Array(repeating: Self.bits([]), count: 7)
        )
        #expect(missing.draws(level: 4, blockOrigin: CellCoordinate(x: 0, y: 0), isLand: false))
    }

    /// The fixed exception shows its nodes in the north-west corner only, in every world.
    @Test func theExceptionNodesShowNorthWest() throws {
        let tree = try Self.tamriel()
        let path = try #require(tree.path(level: 16, blockOrigin: CellCoordinate(x: -48, y: 32)))
        let parents = Self.bits(Set(path.dropLast()))
        func visibility(at cell: CellCoordinate) -> LODCellVisibility {
            LODCellVisibility(
                tree: tree, cell: cell, own: parents,
                neighbours: Array(repeating: Self.bits([]), count: 8)
            )
        }
        let block = CellCoordinate(x: -48, y: 32)
        #expect(visibility(at: CellCoordinate(x: -9, y: 23)).draws(
            level: 16,
            blockOrigin: block,
            isLand: true
        ))
        #expect(!visibility(at: CellCoordinate(x: -8, y: 23)).draws(
            level: 16,
            blockOrigin: block,
            isLand: true
        ))
        #expect(LODCellVisibility.neighbourCells(of: CellCoordinate(x: 0, y: 0)).count == 8)
    }
}
