// The world map's LOD blocks: the whole LOD area tiled at one locked terrain level and
// one locked object level (docs/skyrim/ui/world-map.md#world-map).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyTerrain
import Testing

struct LockedLODSelectionTests {
    /// An area of 256 cells from (-96, -96), with levels 4 to 32.
    private static func settings() throws -> LODSettings {
        var data = Data()
        data.appendUInt16(UInt16(bitPattern: Int16(-96)))
        data.appendUInt16(UInt16(bitPattern: Int16(-96)))
        data.appendUInt32(256)
        data.appendUInt32(4)
        data.appendUInt32(32)
        return try LODSettings(data: data)
    }

    /// Terrain at 32 gives 8 x 8 blocks, objects at 16 give 16 x 16.
    @Test func theVanillaLevelsTileTheWholeArea() throws {
        let blocks = try DistantLODSelection.lockedBlocks(
            worldspace: "Tamriel", settings: Self.settings()
        )
        let terrain = blocks.filter { $0.kind == .terrain }
        let objects = blocks.filter { $0.kind == .objects }
        #expect(terrain.count == 64)
        #expect(objects.count == 256)
        #expect(terrain.allSatisfy { $0.level == 32 && $0.clipMask == nil })
        #expect(objects.allSatisfy { $0.level == 16 })
        #expect(terrain.first?.path == "meshes\\terrain\\tamriel\\tamriel.32.-96.-96.btr")
        #expect(objects.first?.path == "meshes\\terrain\\tamriel\\objects\\tamriel.16.-96.-96.bto")
    }

    /// A level the world does not have becomes its nearest level.
    @Test func aMissingLevelBecomesTheNearestOne() throws {
        let levels = LockedLODLevels(terrain: 30, objects: 5)
        let blocks = try DistantLODSelection.lockedBlocks(
            worldspace: "Tamriel", settings: Self.settings(), levels: levels
        )
        #expect(Set(blocks.filter { $0.kind == .terrain }.map(\.level)) == [32])
        #expect(Set(blocks.filter { $0.kind == .objects }.map(\.level)) == [4])
    }

    @Test func theLockedOriginsStepByTheLevel() throws {
        let origins = try DistantLODSelection.lockedOrigins(settings: Self.settings(), level: 128)
        #expect(origins == [
            CellCoordinate(x: -96, y: -96), CellCoordinate(x: -96, y: 32),
            CellCoordinate(x: 32, y: -96), CellCoordinate(x: 32, y: 32)
        ])
        #expect(try DistantLODSelection.lockedOrigins(settings: Self.settings(), level: 0).isEmpty)
    }
}
