// Which worldspace the world map shows: the top parent of the place outside, or the
// fallback (docs/skyrim/ui/world-map.md#world-map).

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

    /// The parent's model with the parent's map data, else the world's own, else the default.
    @Test func theCloudModelComesFromTheParentTheWorldOrTheDefault() throws {
        func world(
            _ formID: UInt32, _ editorID: String, clouds: String? = nil, parent: UInt32? = nil,
            usesParentMap: Bool = false
        ) -> Data {
            var fields = ESMFixture.field("EDID", ESMFixture.zstring(editorID))
            if let parent {
                var wnam = Data(), pnam = Data()
                wnam.appendUInt32(parent)
                pnam.appendUInt16(usesParentMap ? Worldspace.ParentFlags.useMapData.rawValue : 0)
                fields += ESMFixture.field("WNAM", wnam) + ESMFixture.field("PNAM", pnam)
            }
            if let clouds {
                fields += ESMFixture.field("MODL", ESMFixture.zstring(clouds))
            }
            fields += ESMFixture.field("DATA", Data([0]))
            return ESMFixture.record("WRLD", formID: formID, data: fields)
        }
        let file = try ESMFixture.plugin(records: [
            world(0x3C, "Plain"),
            world(0x500, "Isle", clouds: "Sky\\Isle.nif"),
            world(0x501, "IsleTown", clouds: "Sky\\Town.nif", parent: 0x500, usesParentMap: true),
            world(0x502, "IsleCave", clouds: "Sky\\Cave.nif", parent: 0x500),
            world(0x503, "PlainTown", clouds: "Sky\\Own.nif", parent: 0x3C, usesParentMap: true)
        ])
        let records = MenuRecordData(
            loadOrder: LoadOrderPlugins([("Base.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
        func model(_ name: String) throws -> String {
            try records.mapCloudModel(of: #require(records.worldspaces[name]))
        }
        #expect(try model("Plain") == "Sky\\SkyrimWorldMapCloudBank.nif")
        #expect(try model("Isle") == "Sky\\Isle.nif")
        #expect(try model("IsleTown") == "Sky\\Isle.nif")
        #expect(try model("IsleCave") == "Sky\\Cave.nif")
        #expect(try model("PlainTown") == "Sky\\Own.nif")
    }

    /// A fixed world pivots on its `WCTR` cell's centre; any other on its bounds' centre.
    @Test func aWorldPivotsOnItsCentreCellOrItsBounds() throws {
        var fixed = ESMFixture.field("EDID", ESMFixture.zstring("Arena"))
        fixed += ESMFixture.field("DATA", Data([Worldspace.Flags.fixedDimensions.rawValue]))
        var centre = Data()
        centre.appendUInt16(1)
        centre.appendUInt16(2)
        fixed += ESMFixture.field("WCTR", centre)
        var open = ESMFixture.field("EDID", ESMFixture.zstring("Isle"))
        open += ESMFixture.field("DATA", Data([0]))
        var low = Data(), high = Data()
        low.appendFloat32(-1000)
        low.appendFloat32(-2000)
        high.appendFloat32(3000)
        high.appendFloat32(4000)
        open += ESMFixture.field("NAM0", low) + ESMFixture.field("NAM9", high)
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("WRLD", formID: 0x700, data: fixed),
            ESMFixture.record("WRLD", formID: 0x701, data: open)
        ])
        let records = MenuRecordData(
            loadOrder: LoadOrderPlugins([("Base.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
        #expect(records.mapPivot(of: "Arena") == SIMD2(6144, 10240))
        #expect(records.mapPivot(of: "Isle") == SIMD2(1000, 1000))
        #expect(records.mapPivot(of: "Nowhere") == nil)
    }
}
