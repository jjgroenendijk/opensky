// `sCleared` under a cleared location: the plugin's string, or the engine's own.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenus
import Testing

@MainActor
struct MapClearedTextTests {
    private let host = MenuHost()

    @Test func theClearedTextIsTheSettingWhenAPluginHasOne() throws {
        #expect(MapWorldAdapter(game: host).clearedText == WorldNoticeText.cleared.fallback)

        let records = FakeMenuRecords()
        records.gameSettings = try GameSettingStore(plugins: [(
            "Base.esm",
            GameSettingFixture.plugin(settings: ["sCleared": .text("Emptied")])
        )])
        host.menuRecords = records
        host.localizedStringsLoader = {
            LocalizedStrings(vfs: InMemoryFileSource(files: [:]), pluginName: "Base.esm")
        }

        #expect(MapWorldAdapter(game: host).clearedText == "Emptied")
    }
}
