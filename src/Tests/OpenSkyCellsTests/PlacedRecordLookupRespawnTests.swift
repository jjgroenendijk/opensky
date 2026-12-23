// What the timed respawn of a dead actor asks the records: its encounter zones, the cell its
// body lies in, and the worldspace that holds its persistent cell.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct PlacedRecordLookupRespawnTests {
    private static let kept: UInt32 = 0x900
    private static let resets: UInt32 = 0x901

    private static func link(_ zone: UInt32?) -> Data {
        guard let zone else { return Data() }
        var data = Data()
        data.appendUInt32(zone)
        return ESMFixture.field("XEZN", data)
    }

    private static func achr(_ formID: UInt32, zone: UInt32?) -> Data {
        var name = Data()
        name.appendUInt32(0x700)
        return ESMFixture.record(
            "ACHR", formID: formID, flags: 0x400,
            data: ESMFixture.field("NAME", name) + link(zone)
                + ESMFixture.field("DATA", Data(count: 24))
        )
    }

    private static let zones = [(kept, UInt8(1)), (resets, 0)].reduce(into: Data()) { data, zone in
        data += ESMFixture.record("ECZN", formID: zone.0, data: ESMFixture.field(
            "DATA", Data(count: 8) + Data([0xFF, 30, zone.1, 0])
        ))
    }

    private static func lookup(_ groups: Data) throws -> PlacedRecordLookup {
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + groups
                + ESMFixture.topGroup("ECZN", contents: zones)
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)]))
    }

    /// A worldspace with a persistent actor 0x210 on the ground of its cell at 0, 0.
    private static func world(actor: UInt32?, cell: UInt32?, world: UInt32?) throws
        -> PlacedRecordLookup
    {
        let record = ESMFixture.record(
            "WRLD", formID: 0x3C,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Tamriel")) + link(world)
        )
        let persistent = ESMFixture.record("CELL", formID: 0x3D, flags: 0x400, data: Data())
            + ESMFixture.childGroup(parent: 0x3D, groupType: 6, contents: ESMFixture.childGroup(
                parent: 0x3D, groupType: 8, contents: achr(0x210, zone: actor)
            ))
        let grid = ESMFixture.record(
            "CELL", formID: 0x3E,
            data: ESMFixture.field("XCLC", Data(count: 12)) + link(cell)
        )
        let block = ESMFixture.exteriorBlock(
            x: 0, y: 0, groupType: 4,
            contents: ESMFixture.exteriorBlock(x: 0, y: 0, groupType: 5, contents: grid)
        )
        return try lookup(ESMFixture.topGroup("WRLD", contents: record + ESMFixture.childGroup(
            parent: 0x3C, groupType: 1, contents: persistent + block
        )))
    }

    private static func isKept(_ lookup: PlacedRecordLookup) throws -> Bool {
        let actor = try #require(lookup.entry(for: .plugin(name: "skyrim.esm", objectID: 0x210)))
        return lookup.isInZoneThatNeverResets(actor)
    }

    /// One zone that never resets is enough, whichever of the three names it.
    @Test func anyZoneOfAnActorOutdoorsKeepsItDead() throws {
        #expect(try Self.isKept(Self.world(actor: Self.kept, cell: Self.resets, world: nil)))
        #expect(try Self.isKept(Self.world(actor: Self.resets, cell: Self.kept, world: nil)))
        #expect(try Self.isKept(Self.world(actor: nil, cell: Self.resets, world: Self.kept)))
        #expect(try !Self.isKept(Self.world(actor: Self.resets, cell: nil, world: Self.resets)))
        // A link to a record that is no zone counts as none.
        #expect(try !Self.isKept(Self.world(actor: 0x3D, cell: 0x999, world: nil)))
    }

    @Test func theZoneOfAnInteriorCounts() throws {
        for (zone, keeps) in [(Self.kept, true), (Self.resets, false)] {
            let lookup = try Self.lookup(ESMFixture.topGroup(
                "CELL", contents: CellSceneFixture().interiorCellGroup(
                    formID: 0x1000, refs: Self.achr(0x210, zone: nil), cellFields: Self.link(zone)
                )
            ))
            #expect(try Self.isKept(lookup) == keeps)
        }
    }

    @MainActor
    @Test func anObjectHasNoZoneOfAnActor() throws {
        let lookup = try Self.world(actor: nil, cell: nil, world: Self.kept)
        let object = try FakeRuntimeStateWorld.referenceEntry(objectID: 0x210)
        #expect(!lookup.isInZoneThatNeverResets(object))
    }

    @Test func aGridSquareNamesItsCellRecordOnlyWithAWorldspace() throws {
        let lookup = try Self.world(actor: nil, cell: nil, world: nil)
        let square = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        #expect(lookup.cellFormID(at: square, worldspace: "tamriel") == FormID(0x3E))
        #expect(lookup.cellFormID(at: square, worldspace: nil) == nil)
        #expect(lookup.cellFormID(at: square, worldspace: "Gone") == nil)
        let house = CellSceneLocation.interior(FormID(0x1000))
        #expect(lookup.cellFormID(at: house, worldspace: nil) == FormID(0x1000))
    }

    /// Two worldspaces that name each other end the search.
    @Test func aChildWorldspaceUsesTheSkyCellOfItsParent() throws {
        let fixtures = try CellSceneFixture()
        let sky = Worldspace.ParentFlags.useSkyCell.rawValue
        let lookup = try Self.lookup(ESMFixture.topGroup(
            "WRLD", contents: fixtures.worldRecord(formID: 0x3C, editorID: "Tamriel")
                + fixtures.worldRecord(
                    formID: 0x500, editorID: "RiftenWorld", parent: 0x3C, parentFlags: sky
                )
                + fixtures.worldRecord(formID: 0x501, editorID: "Blackreach", parent: 0x3C)
                + fixtures.worldRecord(
                    formID: 0x502, editorID: "One", parent: 0x503, parentFlags: sky
                )
                + fixtures.worldRecord(
                    formID: 0x503, editorID: "Two", parent: 0x502, parentFlags: sky
                )
        ))
        #expect(lookup.persistentCellWorld(of: "RiftenWorld") == "Tamriel")
        #expect(lookup.persistentCellWorld(of: "Blackreach") == "Blackreach")
        #expect(lookup.persistentCellWorld(of: "Gone") == "Gone")
        #expect(lookup.persistentCellWorld(of: "One") == "Two")
    }
}
