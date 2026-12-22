// The local map title: the interior's name, and "Cleared" for a clearable location that was
// cleared once.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct MapLocalTitleTests {
    private let host = MenuHost()
    private let records = FakeMenuRecords()
    private let scene = FakeCellScenePort()

    init() throws {
        records.locationStore = try LocationStoreFixture.store(
            keywords: [LocationStoreFixture.clearable]
        )
        host.menuRecords = records
        host.localizedStringsLoader = {
            LocalizedStrings(vfs: InMemoryFileSource(files: [:]), pluginName: "Test.esm")
        }
        let cell = CellSceneLocation.interior(FormID(0x1000))
        scene.locationKey = CellLocationKey(
            location: cell, locationLink: nil, ownerPluginName: nil, worldspace: nil
        )
        host.fakeStreamer.residents.residentSceneResult = scene
        host.fakeStreamer.currentCellLocation = cell
        host.fakeStreamer.isInterior = true
        host.fakeStreamer.playerCellNames = (cell: .inline("Dusty Barrow"), world: nil)
        host.fakeRuntimeStateWorld.locationResult = LocationStoreFixture.barrow
    }

    private func clearOnce() {
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.everCleared, true)
        host.fakeWorldState.componentResult = state
    }

    @Test func anInteriorShowsItsNameAndClearedOnceItWas() {
        let map = MapWorldAdapter(game: host)
        #expect(map.localMapTitle == LocalMapTitle(name: "Dusty Barrow", isCleared: false))
        clearOnce()
        #expect(map.localMapTitle == LocalMapTitle(name: "Dusty Barrow", isCleared: true))
    }

    /// The cell's own name, "Dusty Barrow", is not used outdoors.
    @Test func outdoorsTheTitleIsTheLocationsName() throws {
        host.fakeStreamer.isInterior = false
        let records = FakeMenuRecords()
        records.locationStore = try LocationStoreFixture.store(keywords: [], name: "Fallen Camp")
        host.menuRecords = records
        #expect(MapWorldAdapter(game: host).localMapTitle.name == "Fallen Camp")
    }

    @Test func outdoorsWithoutALocationTheTitleIsTheWorldsName() {
        host.fakeStreamer.isInterior = false
        host.fakeStreamer.playerCellNames = (
            cell: .inline("Wilderness"), world: .inline("Skyrim")
        )
        host.fakeRuntimeStateWorld.locationResult = nil
        clearOnce()
        #expect(MapWorldAdapter(game: host).localMapTitle
            == LocalMapTitle(name: "Skyrim", isCleared: false))
    }

    /// The zone names the barrow, so the cell's own missing location does not matter.
    @Test func theEncounterZonesLocationAnswersFirst() throws {
        let zone = ESMFixture.field("DATA", ESMFixture.u32(0, 0x500, 0))
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "ECZN", contents: ESMFixture.record("ECZN", formID: 0x880, data: zone)
        ))
        records.encounterZones = EncounterZoneStore(plugins: [(LocationStoreFixture.plugin, file)])
        scene.encounterZone = FormID(0x880)
        scene.ownerPluginName = LocationStoreFixture.plugin
        host.fakeRuntimeStateWorld.locationResult = nil
        clearOnce()
        #expect(MapWorldAdapter(game: host).localMapTitle.isCleared)
    }

    @Test func aLocationWithoutTheKeywordIsNeverCleared() throws {
        let records = FakeMenuRecords()
        records.locationStore = try LocationStoreFixture.store(keywords: [])
        host.menuRecords = records
        clearOnce()
        #expect(!MapWorldAdapter(game: host).localMapTitle.isCleared)
    }
}
