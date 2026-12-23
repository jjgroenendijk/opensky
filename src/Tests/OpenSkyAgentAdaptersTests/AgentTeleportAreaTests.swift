// A `coc` outside a fixed-dimensions world's area ends at the area's corner, and a save in
// a worldspace no plugin has needs the fallback spot
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

@testable import OpenSkyAgentAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySaveInterface
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct AgentTeleportAreaTests {
    @Test func aCellInsideTheAreaKeepsThePlayer() {
        let grid = CellCoordinate(x: 5, y: -4)
        #expect(AgentTeleportJob.areaCorner(outside: grid, centre: [3, -2]) == nil)
        #expect(AgentTeleportJob.areaCorner(outside: grid, centre: nil) == nil)
    }

    @Test func aCellOutsideTheAreaEndsAtTheCentreCellsCorner() {
        let corner = AgentTeleportJob.areaCorner(
            outside: CellCoordinate(x: 6, y: -2), centre: [3, -2]
        )
        #expect(corner == SIMD2<Float>(3 * 4096, -2 * 4096))
    }

    @Test func theFallbackCellIsNotMovedIntoTheArea() {
        let origin = CellCoordinate(x: 0, y: 0)
        #expect(AgentTeleportJob.areaCorner(outside: origin, centre: [30, 30]) != nil)
        #expect(AgentTeleportJob.areaCorner(
            outside: origin, centre: [30, 30], keepsInArea: false
        ) == nil)
    }

    @Test func onlyAnExteriorPlaceInAnUnknownWorldspaceIsMissing() throws {
        let world = ESMFixture.record(
            "WRLD", formID: 0x3C, data: ESMFixture.field("EDID", ESMFixture.zstring("Tamriel"))
        )
        let plugin = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("WRLD", contents: world)
        )
        let records = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        func isMissing(_ cell: CellSceneLocation, _ world: String?) -> Bool {
            AgentTeleportJob.worldIsMissing(
                for: SavePlayerPlace(cell: cell, feet: .zero, yaw: 0, worldspace: world),
                in: records
            )
        }
        let outside = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        #expect(!isMissing(outside, "Tamriel"))
        #expect(isMissing(outside, "RemovedModWorld"))
        #expect(!isMissing(outside, nil))
        #expect(!isMissing(.interior(FormID(0x10)), nil))
    }

    /// A script's move into the ground ends 32 units above it.
    @Test func aPlaceBelowTheTerrainIsRaisedAboveIt() {
        let feet = SIMD3<Float>(10, 20, 100)
        #expect(AgentTeleportJob.raised(feet, above: 150) == SIMD3(10, 20, 182))
        #expect(AgentTeleportJob.raised(feet, above: 100) == feet)
        #expect(AgentTeleportJob.raised(feet, above: nil) == feet)
    }
}
