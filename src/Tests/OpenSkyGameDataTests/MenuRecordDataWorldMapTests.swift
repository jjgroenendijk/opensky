// Which worldspace the world map shows: the top parent of the place outside, or the
// fallback (docs/engine/world-map.md#world-map).

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct MenuRecordDataWorldMapTests {
    private static func world(
        _ formID: UInt32, _ editorID: String, parent: UInt32? = nil, flags: UInt8 = 0
    ) -> Data {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring(editorID))
        if let parent {
            var wnam = Data()
            wnam.appendUInt32(parent)
            fields += ESMFixture.field("WNAM", wnam)
        }
        fields += ESMFixture.field("DATA", Data([flags]))
        return ESMFixture.record("WRLD", formID: formID, data: fields)
    }

    private static func records() throws -> MenuRecordData {
        let file = try ESMFixture.plugin(records: [
            world(0x3C, "Tamriel"),
            world(0x500, "WhiterunWorld", parent: 0x3C),
            world(0x501, "MarketWorld", parent: 0x500),
            world(0x600, "Sovngarde", flags: Worldspace.Flags.fixedDimensions.rawValue)
        ])
        return MenuRecordData(
            loadOrder: LoadOrderPlugins([("Base.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
    }

    @Test func aChildWorldspaceShowsItsTopParentsMap() throws {
        let records = try Self.records()
        #expect(records.worldMapWorldspace(for: "MarketWorld", fallback: "Tamriel")?
            .editorID == "Tamriel")
        #expect(records.worldMapWorldspace(for: "Tamriel", fallback: "Tamriel")?
            .editorID == "Tamriel")
    }

    @Test func aFixedOrUnknownWorldspaceShowsTheFallback() throws {
        let records = try Self.records()
        #expect(records.worldMapWorldspace(for: "Sovngarde", fallback: "Tamriel")?
            .editorID == "Tamriel")
        #expect(records.worldMapWorldspace(for: nil, fallback: "Tamriel")?.editorID == "Tamriel")
        #expect(records.worldMapWorldspace(for: "Nowhere", fallback: "Tamriel")?
            .editorID == "Tamriel")
    }
}
