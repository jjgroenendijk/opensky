// The map adapter hands the local map look to the session, reads north from the
// NorthMarker, and names a nameless marker by its regions.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct MapLocalMapReadsTests {
    private let host = MenuHost()
    private typealias Fixture = ESMFixture

    @Test func theLocalMapLookAndNorthGoThroughTheSession() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let map = MapWorldAdapter(game: host)
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook != nil)
        #expect(map.localMapNorth == 0, "outdoors in a world without fixed dimensions")
        let interior = FakeCellScenePort()
        interior.references = .empty
        host.fakeStreamer.interiorScene = interior
        #expect(map.localMapNorth == 0, "an interior without a NorthMarker")
    }

    /// A marker without `FULL` takes the regions' map name, then the world's, then
    /// "Wilderness".
    @Test func aNamelessMarkerTakesThePlaceName() throws {
        let marker = Fixture.recordBytes("REFR", formID: 0x900, fields: [
            ("NAME", Fixture.u32(0x10)),
            ("XMRK", Data()),
            ("FNAM", Fixture.u8(0x03)),
            ("TNAM", Fixture.u8(2, 0)),
            ("DATA", Fixture.f32(100, 200, 300, 0, 0, 0))
        ])
        let world = Fixture.recordBytes("WRLD", formID: 0x3C, fields: [
            ("EDID", Fixture.zstring("Tamriel"))
        ])
        let cell = Fixture.recordBytes("CELL", formID: 0xD74, fields: [("DATA", Fixture.u16(0))])
        let persistent = Fixture.childGroup(parent: 0xD74, groupType: 8, contents: marker)
        let children = Fixture.childGroup(parent: 0xD74, groupType: 6, contents: persistent)
        let file = try ESMFile(data: Fixture.tes4() + Fixture.topGroup(
            "WRLD",
            contents: world
                + Fixture.childGroup(parent: 0x3C, groupType: 1, contents: cell + children)
        ))
        let records = FakeMenuRecords()
        records.menuRecords = MenuRecordData(
            loadOrder: LoadOrderPlugins([("Skyrim.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
        host.menuRecords = records
        let sites = MapWorldAdapter(game: host).mapMarkerSites()
        #expect(sites.map(\.name) == [RegionPlaceName.wilderness])
    }
}
