// The System page's Controls list: one row per remappable gameplay action, named by
// the key name table, and the calls the page makes by name.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct SystemMenuMovieCallsTests {
    @Test func mappingRowsNameEachRemappableGameplayKey() {
        let rows = SystemMenuMovieBridge.mappingRows(InputBindings()) { code in
            code == 0x11 ? "W" : "Key \(code)"
        }
        let forward = rows.first { $0["text"] == .string("Forward") }
        #expect(forward?["buttonName"] == .string("W"))
        #expect(forward?["buttonID"] == .integer(0x11))
        #expect(!rows.contains { $0["text"] == .string("Accept") }, "menu keys are not listed")
        let order = rows.compactMap { row -> Double? in
            if case let .number(index)? = row["sortIndex"] {
                index
            } else {
                nil
            }
        }
        #expect(order == order.sorted())
    }

    @Test func requestsUseTheMovieNames() {
        #expect(SystemMenuMovieBridge.Request.saveList.rawValue == "SAVE")
        #expect(SystemMenuMovieBridge.Request.startRemap.rawValue == "StartRemapMode")
        #expect(!SystemMenuMovieBridge.quietRequests.contains("SAVE"))
    }

    /// The movie's own callback changes the tab, so its page starts as in the game.
    @MainActor
    @Test func bothPagesOpenThroughTheSavedTabCall() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["ShowMenu", "RestoreSavedSettings"])
        SystemMenuMovieBridge.activate(runtime: runtime) {}
        #expect(log.names == ["ShowMenu", "RestoreSavedSettings"])
        #expect(log.arguments(of: "RestoreSavedSettings") == [.integer(2), .boolean(false)])
        QuestJournalMovieBridge.activate(runtime: runtime)
        #expect(log.arguments(of: "RestoreSavedSettings") == [.integer(0), .boolean(false)])
    }

    @MainActor
    @Test func theSaveRowsAndLoadAreDisabledApart() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        SystemMenuMovieBridge.activate(
            runtime: runtime, buttonName: { _ in nil },
            rowStates: { SystemMenuRowStates(savingDisabled: true) }, onClose: {}
        )
        let rows = (0 ..< 6).map { _ in runtime.runtime.makeObject() }
        let ask = rows.map(AS2Value.object) + [.boolean(false)]
        runtime.callHost("SetSaveDisabled", arguments: ask)
        let disabled = { rows.map { $0.ownProperty("disabled")?.value } }
        #expect(disabled() == [.boolean(true), .boolean(true), .boolean(false), nil, nil, nil])
        SystemMenuMovieBridge.registerRowStates(runtime: runtime) {
            SystemMenuRowStates(loadingDisabled: true)
        }
        runtime.callHost("SetSaveDisabled", arguments: ask)
        #expect(disabled() == [.boolean(false), .boolean(false), .boolean(true), nil, nil, nil])
    }

    @MainActor
    @Test func aRefreshAsksTheMovieForItsRowsAgain() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["RefreshSystemButtons"])
        SystemMenuMovieBridge.refreshRows(runtime: runtime)
        #expect(log.names == ["RefreshSystemButtons"])
    }

    @Test func theQuitRowLearnsItRunsOnPC() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        SystemMenuMovieBridge.prepare(runtime: runtime)
        #expect(runtime.callHost("RequestIsOnPC", arguments: []) == .boolean(true))
    }

    /// The movie sorts and draws the list in the same script as its request, so the
    /// rows must be in it when the call returns. Other calls wait in the queue.
    @MainActor
    @Test func controlsRowsFillTheListDuringTheRequest() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        var queued: [SystemMenuMovieBridge.Request] = []
        SystemMenuMovieBridge.registerCalls(
            runtime: runtime,
            mappings: {
                [.init(text: "Forward", sortIndex: 0, buttonName: "W", buttonID: 0x11)]
            },
            onCall: { queued.append($0.request) }
        )
        let list = runtime.runtime.makeArray([])
        _ = runtime.callHost("RequestInputMappings", arguments: [.object(list)])
        let row = list.lookup("0")?.property.value.objectValue
        #expect(row?.lookup("text")?.property.value == .string("Forward"))
        #expect(queued.isEmpty)
        _ = runtime.callHost("SAVE", arguments: [])
        #expect(queued == [.saveList])
        #expect(SystemMenuMovieBridge.mappingListPath.hasSuffix("InputMappingPanel/List_mc"))
    }

    @MainActor
    @Test func theProbeAnswersControlsWithTheDefaultBindings() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        SystemMenuMovieBridge.registerDefaultCalls(runtime: runtime)
        let list = runtime.runtime.makeArray([])
        _ = runtime.callHost("RequestInputMappings", arguments: [.object(list)])
        #expect(list.lookup("0")?.property.value.objectValue != nil)
        #expect(SystemMenuMovieBridge.shownMappingRows(runtime: runtime) == 0, "no list clip")
    }

    /// The movie's Quit list has no Cancel row, and its highlight is the selection.
    @MainActor
    @Test func theQuitReadoutFollowsTheMovieList() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        var parent = runtime.root
        for name in SystemMenuMovieBridge.quitListPath.split(separator: "/") {
            let child = SWFDisplayObject(content: .clip(nil))
            child.name = String(name)
            parent.addChild(child, atDepth: 1)
            parent = child
        }
        MenuMovieEntryList.publish(
            [["text": .string("Main Menu")], ["text": .string("Desktop")]],
            atPath: SystemMenuMovieBridge.quitListPath, runtime: runtime
        )
        parent.object.assign(.integer(1), for: "iSelectedIndex")
        let shown = SystemMenuMovieBridge.listRows(
            atPath: SystemMenuMovieBridge.quitListPath, runtime: runtime
        )
        #expect(shown.rows == ["Main Menu", "Desktop"])
        #expect(shown.selectedIndex == 1)
    }

    /// The game shows the `$CREATIONS` row; its press opens a store OpenSky does not have.
    @Test func theCreationsAnswerWaitsForTheFilledList() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        SystemMenuMovieBridge.prepare(runtime: runtime)
        #expect(runtime.callHost(SystemMenuMovieBridge.showModCall, arguments: []) == .undefined)
        #expect(runtime.callHost("ModManager", arguments: []) == .undefined)
    }

    /// The version field gets the app's version, never the movie's placeholder.
    @Test func theVersionFieldGetsTheAppVersion() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        SystemMenuMovieBridge.prepare(runtime: runtime)
        let field = runtime.runtime.makeObject()
        let log = runtime.runtime.makeObject()
        AS2Runtime.method(runtime.runtime, on: log, name: "set") { context in
            log.assign(context.arguments.first ?? .undefined, for: "written")
            return .undefined
        }
        let setter = log.lookup("set")?.property.value.objectValue
        _ = field.addAccessor(name: "text", getter: nil, setter: setter)
        runtime.callHost(SystemMenuMovieBridge.versionTextCall, arguments: [.object(field)])
        let written = log.lookup("written")?.property.value
        #expect(written == .string(SystemMenuMovieBridge.appVersion))
    }

    /// `SystemPage.handleInput` goes back on `NavigationCode.TAB` and ignores `ESCAPE`.
    @Test func cancelReachesThePagesAsTab() {
        #expect(SystemMenuMovieBridge.pageKey(.button(.cancel))?.code == SWFKeyCode.tab)
        #expect(SystemMenuMovieBridge.pageKey(.button(.xButton))?.code == 88)
        #expect(SystemMenuMovieBridge.pageKey(.move(.down)) == nil)
    }
}
