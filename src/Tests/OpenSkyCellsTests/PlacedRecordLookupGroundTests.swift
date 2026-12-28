// The ground of an exterior cell that is not loaded: its LAND, the parent world's LAND or
// default height, and its water. Synthetic records only.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

struct PlacedRecordLookupGroundTests {
    /// A cell of square (1, 0) with an optional flat LAND.
    private struct CellSpec {
        var id: UInt32
        var land: Float?
        var hasWater = false
        var waterHeight: Float?
    }

    private static let point = SIMD2<Float>(5000, 700)

    /// A flat LAND: the anchor is stored divided by 8.
    private static func land(height: Float, flags: UInt32 = 0x7) -> Data {
        var data = Data()
        data.appendUInt32(flags)
        var heights = Data()
        heights.appendFloat32(height / 8)
        heights.append(contentsOf: [UInt8](repeating: 0, count: Land.vertexCount + 3))
        return ESMFixture.record(
            "LAND", formID: 0x700,
            data: ESMFixture.field("DATA", data) + ESMFixture.field("VHGT", heights)
        )
    }

    private static func world(
        _ record: Data, id: UInt32, cells: [CellSpec], blockLabel: Int16 = 0, landFlags: UInt32 = 7
    ) throws -> Data {
        let fixtures = try CellSceneFixture()
        let children = cells.reduce(into: Data()) { data, cell in
            data += ESMFixture.record("CELL", formID: cell.id, data: fixtures.cellFields(
                editorID: "Cell\(cell.id)", grid: (x: 1, y: 0), flags: cell.hasWater ? 2 : 0,
                waterHeightBits: cell.waterHeight?.bitPattern
            ))
            guard let height = cell.land else { return }
            data += ESMFixture.childGroup(
                parent: cell.id, groupType: 6, contents: ESMFixture.childGroup(
                    parent: cell.id, groupType: 9, contents: land(height: height, flags: landFlags)
                )
            )
        }
        return record + ESMFixture.childGroup(
            parent: id, groupType: 1, contents: ESMFixture.exteriorBlock(
                x: blockLabel, y: 0, groupType: 4, contents: ESMFixture.exteriorBlock(
                    x: blockLabel, y: 0, groupType: 5, contents: children
                )
            )
        )
    }

    private static func lookup(_ worlds: Data) throws -> PlacedRecordLookup {
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("WRLD", contents: worlds)
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)]))
    }

    private static func tamriel() throws -> Data {
        try CellSceneFixture().worldRecord(
            formID: 0x3C, editorID: "Tamriel", defaultWaterHeight: -14000
        )
    }

    /// The land counts, a higher water replaces it, and a wrong block label hides neither.
    @Test(arguments: [Int16(0), 5])
    func theHigherOfLandAndWaterIsTheGround(blockLabel: Int16) throws {
        let lookup = try Self.lookup(Self.world(
            Self.tamriel(), id: 0x3C,
            cells: [
                CellSpec(id: 0x3E, land: 80),
                CellSpec(id: 0x3F, land: 80, hasWater: true, waterHeight: 200),
                CellSpec(id: 0x40, land: 80, hasWater: true)
            ],
            blockLabel: blockLabel
        ))
        #expect(lookup.groundHeight(inCell: FormID(0x3E), at: Self.point) == 80)
        #expect(lookup.groundHeight(inCell: FormID(0x3F), at: Self.point) == 200)
        #expect(lookup.groundHeight(inCell: FormID(0x40), at: Self.point) == 80)
        #expect(lookup.groundHeight(inCell: FormID(0x999), at: Self.point) == nil)
    }

    /// Without LAND, or with a LAND that marks its heights as absent, the default counts.
    @Test func aCellWithoutLandHeightsTakesTheWorldsDefault() throws {
        let bare = try Self.lookup(Self.world(
            Self.tamriel(), id: 0x3C, cells: [CellSpec(id: 0x3E)]
        ))
        #expect(bare.groundHeight(inCell: FormID(0x3E), at: Self.point) == -27000)
        let flagged = try Self.lookup(Self.world(
            Self.tamriel(), id: 0x3C, cells: [CellSpec(id: 0x3E, land: 80)], landFlags: 0x6
        ))
        #expect(flagged.groundHeight(inCell: FormID(0x3E), at: Self.point) == -27000)
    }

    /// A city world that takes its parent's land stands on the parent's cell.
    @Test func aCityCellTakesTheParentsLand() throws {
        let city = try CellSceneFixture().worldRecord(
            formID: 0x500, editorID: "WhiterunWorld", parent: 0x3C, parentFlags: 1
        )
        let lookup = try Self.lookup(
            Self.world(Self.tamriel(), id: 0x3C, cells: [CellSpec(id: 0x3E, land: 160)])
                + Self.world(city, id: 0x500, cells: [CellSpec(id: 0x501)])
        )
        #expect(lookup.groundHeight(inCell: FormID(0x501), at: Self.point) == 160)
    }

    @Test func aCityThatTakesItsParentsLandSharesIt() throws {
        let fixtures = try CellSceneFixture()
        let lookup = try Self.lookup(
            Self.tamriel()
                + fixtures.worldRecord(
                    formID: 0x500,
                    editorID: "City",
                    parent: 0x3C,
                    parentFlags: 1
                )
                + fixtures.worldRecord(formID: 0x600, editorID: "Island")
        )
        #expect(lookup.sharesLand("Tamriel", "tamriel"))
        #expect(lookup.sharesLand("City", "Tamriel"))
        #expect(!lookup.sharesLand("Island", "Tamriel"))
        #expect(!lookup.sharesLand("Unknown", "Tamriel"))
    }
}
