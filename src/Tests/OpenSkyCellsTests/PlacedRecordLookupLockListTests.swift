// Which actors a cell's lock list names (docs/skyrim/world/locks.md#cell-lock-lists).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct PlacedRecordLookupLockListTests {
    private static func formIDBytes(_ value: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(value)
        return data
    }

    private static func cell(_ formID: UInt32, list: UInt32?, fixtures: CellSceneFixture) -> Data {
        fixtures.interiorCellGroup(
            formID: formID, refs: Data(),
            cellFields: list.map { ESMFixture.field("XILL", formIDBytes($0)) } ?? Data()
        )
    }

    private static func lookup() throws -> PlacedRecordLookup {
        let fixtures = try CellSceneFixture()
        let npcs = [UInt32(0x500), 0x501, 0x502]
            .map { ESMFixture.record("NPC_", formID: $0, data: Data()) }
            .reduce(Data(), +)
        let lists = ESMFixture.record(
            "FLST", formID: 0x600,
            data: [UInt32(0x501), 0x601, 0x700].map { ESMFixture.field("LNAM", formIDBytes($0)) }
                .reduce(Data(), +)
        ) + ESMFixture.record(
            "FLST",
            formID: 0x601,
            data: ESMFixture.field("LNAM", formIDBytes(0x502))
        )
            + ESMFixture.record("FLST", formID: 0x602, data: Data())
        let cells = cell(0x1000, list: 0x500, fixtures: fixtures)
            + cell(0x1001, list: 0x600, fixtures: fixtures)
            + cell(0x1002, list: nil, fixtures: fixtures)
            + cell(0x1003, list: 0x602, fixtures: fixtures)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("NPC_", contents: npcs)
                + ESMFixture.topGroup("FLST", contents: lists)
                + ESMFixture.topGroup("CELL", contents: cells)
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)]))
    }

    @Test func aListNamesAnActorOrTheActorsOfAFormList() throws {
        let lookup = try Self.lookup()
        #expect(lookup.lockListActors(ofCell: FormID(0x1000)) == [FormID(0x500)])
        #expect(
            lookup.lockListActors(ofCell: FormID(0x1001)) == [FormID(0x501)],
            "a list inside the list and a missing form are not members"
        )
        #expect(lookup.lockListActors(ofCell: FormID(0x1002)).isEmpty)
        #expect(lookup.lockListActors(ofCell: FormID(0x1003)).isEmpty, "an empty list is no list")
        #expect(lookup.lockListActors(ofCell: FormID(0x9999)).isEmpty)
    }
}
