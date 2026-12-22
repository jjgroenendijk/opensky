// The Settings page's movie side over a synthetic runtime: the CLI's default rows,
// the rows the options list shows, and the answer to a save.

import Foundation
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

@MainActor
struct SettingsMovieBridgeTests {
    /// Builds the clips down to `path` and returns the last one.
    private static func clips(_ path: String, in runtime: SWFMovieRuntime) -> SWFDisplayObject {
        var parent = runtime.root
        for name in path.split(separator: "/") {
            let node = SWFDisplayObject(content: .clip(nil))
            node.name = String(name)
            parent.addChild(node, atDepth: UInt16(parent.children.count + 1))
            parent = node
        }
        return parent
    }

    /// The IDs the CLI's default rows give a page of `count` movie rows; nil has none.
    private static func sentIDs(_ request: String, count: Int) throws -> [Int?] {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        SettingsMovieBridge.registerDefaults(runtime: runtime)
        let list = runtime.runtime.makeArray(
            (0 ..< count).map { _ in .object(runtime.runtime.makeObject()) }
        )
        runtime.callHost(request, arguments: [.object(list)])
        return list.elements.map { entry in
            guard case let .number(id)? = entry.objectValue?.lookup("ID")?.property.value else {
                return nil
            }
            return Int(id)
        }
    }

    @Test func eachRowGetsTheGamesIDByItsPlace() throws {
        let gameplay = try Self.sentIDs("RequestGameplayOptions", count: 13)
        #expect(gameplay == [0, 1, 2, 3, 4, nil, 6, 7, 8, 9, 10, 11, nil])
        let display = try Self.sentIDs("RequestDisplayOptions", count: 14)
        #expect(display == [13, 14, 15, 16, 17, 18, nil, nil, nil, nil, 23, 24, 25, 26])
        let audio = try Self.sentIDs("RequestAudioOptions", count: 1)
        #expect(audio == [27] + AudioMenuCategory.vanilla.map { Int($0.formID) })
    }

    @Test func aPlaceWithoutARowHasNoID() {
        let id = { (group: PlayerSettingGroup, place: Int) in
            SettingsMovieBridge.movieID(
                group, place: place, category: nil, survivalModeCanBeEnabled: true
            )
        }
        #expect(id(.gameplay, 5) == 5)
        #expect(id(.gameplay, 12) == nil)
        #expect(id(.display, 14) == nil)
        #expect(id(.audio, 1) == nil)
    }

    @Test func theShownRowsAreTheOptionIDsInRowOrder() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        #expect(SettingsMovieBridge.shownRows(runtime: runtime) == nil)
        let list = Self.clips(SettingsMovieBridge.optionsListPath, in: runtime)
        let rows = [3, 1].map { id -> AS2Value in
            let row = runtime.runtime.makeObject()
            row.assign(.integer(id), for: "ID")
            return .object(row)
        }
        list.object.assign(.object(runtime.runtime.makeArray(rows)), for: "EntriesA")
        list.object.assign(.integer(1), for: "iSelectedIndex")
        let shown = try #require(SettingsMovieBridge.shownRows(runtime: runtime))
        #expect(shown.ids == [3, 1])
        #expect(shown.selected == 1)
    }

    @Test func aSaveIsAnsweredOnTheSystemPage() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        let page = Self.clips(SystemMenuMovieBridge.systemPagePath, in: runtime)
        let log = runtime.runtime.makeObject()
        AS2Runtime.method(runtime.runtime, on: page.object, name: "onSettingsSaved") { _ in
            log.assign(.boolean(true), for: "called")
            return .undefined
        }
        SystemMenuMovieBridge.finishSaving(runtime: runtime)
        #expect(log.lookup("called")?.property.value == .boolean(true))
    }

    @Test func closingACategoryShowsTheCategoryList() {
        var page = SettingsPageModel(catalog: PlayerSettingsCatalog.vanilla)
        page.openCategory(.audio)
        #expect(!page.rows.isEmpty)
        page.closeCategory()
        #expect(page.rows.isEmpty)
        #expect(page.selectedCategory == .audio)
    }
}
