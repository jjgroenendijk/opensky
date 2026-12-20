// Placed references live in cell children groups, which a plain index skips; `placedTypes`
// walks them (docs/skyrim/formats/placed-references.md).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct RecordIndexPlacedTests {
    /// An interior cell 0x1234 in block 4, sub-block 2, holding `refs` as temporary children.
    private static func plugin(refs: Data) throws -> ESMFile {
        var flags = Data()
        flags.appendUInt16(1)
        let cell = ESMFixture.record(
            "CELL", formID: 0x1234, data: ESMFixture.field("DATA", flags)
        )
        let temporary = ESMFixture.childGroup(parent: 0x1234, groupType: 9, contents: refs)
        let children = ESMFixture.childGroup(parent: 0x1234, groupType: 6, contents: temporary)
        var subLabel = Data()
        subLabel.appendUInt32(2)
        var blockLabel = Data()
        blockLabel.appendUInt32(4)
        let sub = ESMFixture.group(label: subLabel, groupType: 3, contents: cell + children)
        let block = ESMFixture.group(label: blockLabel, groupType: 2, contents: sub)
        return try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("CELL", contents: block)
        )
    }

    private static func placed(_ type: String, formID: UInt32) -> Data {
        var name = Data()
        name.appendUInt32(0x100)
        return ESMFixture.record(type, formID: formID, data: ESMFixture.field("NAME", name))
    }

    @Test func placedTypesIndexTheReferencesInsideCells() throws {
        let file = try Self.plugin(
            refs: Self.placed("ACHR", formID: 0x210) + Self.placed("ACHR", formID: 0x211)
                + Self.placed("REFR", formID: 0x212)
        )
        let plain = RecordIndex(plugins: [("Mod.esp", file)], recordTypes: ["ACHR"])
        #expect(plain.collectedCount(of: "ACHR") == 0)
        let placed = RecordIndex(
            plugins: [("Mod.esp", file)], recordTypes: ["ACHR"], placedTypes: ["ACHR"]
        )
        #expect(placed.collectedCount(of: "ACHR") == 2)
        #expect(placed.collectedCount(of: "REFR") == 0)
    }
}
