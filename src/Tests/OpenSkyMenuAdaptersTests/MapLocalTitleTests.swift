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

    init() throws {
        let records = FakeMenuRecords()
        records.locationStore = try LocationStoreFixture.store(
            keywords: [LocationStoreFixture.clearable]
        )
        host.menuRecords = records
        host.localizedStringsLoader = {
            LocalizedStrings(vfs: InMemoryFileSource(files: [:]), pluginName: "Test.esm")
        }
        let cell = CellSceneLocation.interior(FormID(0x1000))
        let scene = FakeCellScenePort()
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

    /// The location of the fixture has no name, so the title is empty outdoors.
    @Test func outdoorsTheCellsOwnNameIsNotTheTitle() {
        host.fakeStreamer.isInterior = false
        #expect(MapWorldAdapter(game: host).localMapTitle.name.isEmpty)
    }

    @Test func aLocationWithoutTheKeywordIsNeverCleared() throws {
        let records = FakeMenuRecords()
        records.locationStore = try LocationStoreFixture.store(keywords: [])
        host.menuRecords = records
        clearOnce()
        #expect(!MapWorldAdapter(game: host).localMapTitle.isCleared)
    }
}
