// What plugins after the master files change in the ref type lists of locations
// (docs/skyrim/quests/alias-fills.md#location-alias-reference).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct PlacedRecordLookupSpecialReferenceTests {
    private static func refr(
        _ formID: UInt32, type: UInt32?, place: UInt32?, flags: UInt32 = 0
    ) -> Data {
        var data = ESMFixture.field("NAME", ESMFixture.words([0x700]))
        if let type {
            data += ESMFixture.field("XLRT", ESMFixture.words([type]))
        }
        if let place {
            data += ESMFixture.field("XLRL", ESMFixture.words([place]))
        }
        return ESMFixture.record(
            "REFR", formID: formID, flags: flags,
            data: data + ESMFixture.field("DATA", Data(count: 24))
        )
    }

    private static func plugin(
        _ references: Data,
        masters: [String],
        isMaster: Bool = true
    ) throws -> ESMFile {
        let cell = ESMFixture.record("CELL", formID: 0x1234, data: Data())
            + ESMFixture.childGroup(parent: 0x1234, groupType: 6, contents: ESMFixture.childGroup(
                parent: 0x1234, groupType: 9, contents: references
            ))
        let block = ESMFixture.childGroup(
            parent: 0, groupType: 2,
            contents: ESMFixture.childGroup(parent: 0, groupType: 3, contents: cell)
        )
        return try ESMFile(
            data: ESMFixture.tes4(flags: isMaster ? 1 : 0, masters: masters)
                + ESMFixture.topGroup("CELL", contents: block)
        )
    }

    private static func changes(lastPlugin: String) throws -> [SpecialReferenceChange] {
        let base = try plugin(
            refr(0x20, type: 0x600, place: 0x500) + refr(0x21, type: 0x600, place: 0x500)
                + refr(0x22, type: 0x600, place: 0x500),
            masters: []
        )
        let later = try plugin(
            refr(0x20, type: 0x601, place: 0x500) + refr(0x21, type: 0x600, place: nil)
                + refr(0x22, type: nil, place: 0x500)
                + refr(0x0100_0800, type: 0x600, place: 0x500),
            masters: ["Skyrim.esm"], isMaster: false
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", base), (lastPlugin, later)]
        )).specialReferenceChanges()
    }

    /// A reference without `XLRL` changes nothing, and one without a type drops its entry.
    @Test func aPluginChangesTheEntriesOfItsReferences() throws {
        let found = try Self.changes(lastPlugin: "Mod.esp")
        #expect(found.map(\.replacesEntry) == [true, true, false])
        #expect(found.map(\.types.count) == [1, 0, 1])
        #expect(found.allSatisfy { $0.location.objectID == 0x500 && !$0.isPersistent })
    }

    @Test func aMasterFileChangesNothing() throws {
        #expect(try Self.changes(lastPlugin: "Update.esm").isEmpty)
    }
}
