// The title menu over the real menu stack, a fake world, and fake saves.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import Testing

@MainActor
private final class FakeTitleWorld: TitleMenuWorld, MenuInputConsumer, SaveGameService {
    let menuMode = MenuModeController()
    var saveRows: [SaveSlotRow] = []
    var newGames = 0
    var starts: [NewGameStart] = []
    var quits = 0
    var loaded: [String] = []
    var deleted: [String] = []
    var deleteError: (any Error)?
    var worldHolds = 0
    let isLoadingDisabled = false

    var menuInputConsumer: (any MenuInputConsumer)? {
        self
    }

    var renderer: (any RendererPort)? {
        nil
    }

    var gameFiles: (any GameFileSource)? {
        nil
    }

    var titleSettings: TitleMenuSettings {
        .vanilla
    }

    func showTitleBackdrop(_: Bool) {}

    func holdWorldLoading() {
        worldHolds += 1
    }

    func handleMenuInput(_ event: MenuInputEvent) {}

    func startNewGame(at start: NewGameStart) {
        newGames += 1
        starts.append(start)
    }

    func quitApplication() {
        quits += 1
    }

    func refreshSaveRows() async -> [SaveSlotRow] {
        saveRows
    }

    func saveGame(slot: String?) async throws -> String {
        slot ?? "New"
    }

    func loadGame(slot: String) async throws {
        loaded.append(slot)
    }

    func deleteSave(slot: String) async throws {
        if let deleteError {
            throw deleteError
        }
        deleted.append(slot)
        saveRows.removeAll { $0.slot == slot }
    }
}

struct TitleMenuCoordinatorTests {
    @MainActor
    private static func make() -> (TitleMenuCoordinator, FakeTitleWorld) {
        let world = FakeTitleWorld()
        let menuMode = world.menuMode
        let menu = TitleMenuCoordinator(menuMode: menuMode, saves: world, world: world)
        return (menu, world)
    }

    @Test @MainActor
    func aServiceWithoutAFrameShowsNoPicture() {
        let world = FakeTitleWorld()
        #expect(world.currentFramePicture() == nil)
    }

    /// The movie asks for the Load list after an event; each call is answered once.
    @Test @MainActor
    func loadCallsAreAnsweredThroughThePort() throws {
        let port = try #require(FakeRendererPort())
        let (menu, _) = Self.make()
        let requests: [TitleMenuLoadBridge.Request] = [
            .characters, .characterSelected, .screenshot, .confirmLoad, .load, .delete, .back
        ]
        menu.pendingLoadCalls = requests.map { TitleMenuLoadBridge.Call(request: $0, index: 0) }
        menu.routeMovie(.move(.up), renderer: port)
        #expect(menu.pendingLoadCalls.isEmpty)
        #expect(menu.loadListRows.isEmpty)
        #expect(port.replacedImages == [TitleMenuLoadBridge.screenshotSlot])
        #expect(menu.deleteWork == nil, "no row is chosen, so nothing is deleted")
    }

    /// The movie sends its row; the rows kept beside the movie lose it at once.
    @Test @MainActor
    func theMoviesDeleteRemovesTheChosenSaveButNoImport() async throws {
        let port = try #require(FakeRendererPort())
        let (menu, world) = Self.make()
        world.saveRows = [
            SaveSlotRow(slot: "A", title: "A", detail: "", savedAt: Date()),
            SaveSlotRow(slot: "B", title: "B", detail: "", savedAt: Date()),
            SaveSlotRow(slot: "I", title: "I", detail: "", savedAt: Date(), isImport: true)
        ]
        menu.loadListRows = world.saveRows
        menu.pendingLoadCalls = [.init(request: .delete, index: 1)]
        menu.routeMovie(.button(.xButton), renderer: port)
        #expect(menu.loadListRows.map(\.slot) == ["A", "I"])
        await menu.deleteWork?.value
        #expect(world.deleted == ["B"])
        #expect(menu.lastResult == world.saveTexts.deleted)

        menu.pendingLoadCalls = [.init(request: .delete, index: 1)]
        menu.routeMovie(.button(.xButton), renderer: port)
        #expect(menu.deleteWork == nil)
        #expect(world.deleted == ["B"], "a Skyrim save is never deleted")

        world.deleteError = CocoaError(.fileNoSuchFile)
        menu.deleteSave(slot: "A")
        await menu.deleteWork?.value
        #expect(menu.lastResult?.hasPrefix("Delete failed") == true)
    }

    /// Without the movie, X asks on the engine's own Load page.
    @Test @MainActor
    func theLoadPageAsksBeforeItDeletes() async {
        let (menu, world) = Self.make()
        world.saveRows = [SaveSlotRow(slot: "A", title: "A", detail: "", savedAt: Date())]
        menu.open()
        menu.activate(.load)
        menu.route(.button(.xButton))
        #expect(menu.loadPage?.confirmation != nil)
        #expect(menu.loadPage?.confirmation?.selectedIndex == 1, "the question starts on No")
        menu.route(.button(.accept))
        #expect(menu.deleteWork == nil)
        #expect(world.deleted.isEmpty)
        menu.route(.button(.xButton))
        menu.route(.move(.up))
        menu.route(.button(.accept))
        await menu.deleteWork?.value
        #expect(world.deleted == ["A"])
        #expect(menu.loadPage?.rows.isEmpty == true)
    }

    @Test @MainActor
    func continueShowsOnlyWithSavesAndLoadsTheNewest() async {
        let (menu, world) = Self.make()
        let menuMode = world.menuMode
        #expect(menu.entries == [.new, .load, .quit])
        world.saveRows = [
            SaveSlotRow(
                slot: "Old",
                title: "Old",
                detail: "",
                savedAt: Date(timeIntervalSince1970: 1)
            ),
            SaveSlotRow(
                slot: "New",
                title: "New",
                detail: "",
                savedAt: Date(timeIntervalSince1970: 2)
            )
        ]
        menu.open()
        #expect(menuMode.isWorldSimPaused)
        #expect(menu.snapshot.rows == ["Continue", "New", "Load", "Quit"])
        menu.route(.button(.accept))
        #expect(menu.snapshot.lastResult == "Loading New")
        await menu.loadWork?.value
        #expect(world.loaded == ["New"])
        #expect(!menu.isOpen)
    }

    @Test @MainActor
    func continueNeverPicksASkyrimImport() async {
        let (menu, world) = Self.make()
        let newest = Date(timeIntervalSince1970: 9)
        world.saveRows = [SaveSlotRow(
            slot: "ess:/a.ess",
            title: "A",
            detail: "",
            savedAt: newest,
            isImport: true
        )]
        #expect(menu.entries == [.new, .load, .quit])
        world.saveRows.append(SaveSlotRow(
            slot: "Own",
            title: "Own",
            detail: "",
            savedAt: Date(timeIntervalSince1970: 1)
        ))
        menu.open()
        menu.route(.button(.accept))
        await menu.loadWork?.value
        #expect(world.loaded == ["Own"])
    }

    @Test func importRowsLoadButAreNeverSavedOverOrDeleted() {
        let rows = [
            SaveSlotRow(
                slot: "ess:/a.ess",
                title: "A",
                detail: "",
                savedAt: Date(),
                isImport: true
            ),
            SaveSlotRow(
                slot: "Own",
                title: "Own",
                detail: "",
                savedAt: Date(timeIntervalSince1970: 1)
            )
        ]
        #expect(SaveLoadPageModel(mode: .save, rows: rows).rows.map(\.slot) == ["Own"])
        var load = SaveLoadPageModel(mode: .load, rows: rows)
        #expect(load.rows.map(\.slot) == ["ess:/a.ess", "Own"])
        load.requestDelete()
        #expect(load.confirmation == nil)
        #expect(load.handle(.button(.accept)) == .load(slot: "ess:/a.ess"))
    }

    @Test @MainActor
    func newGameClosesAndStartsTheSession() {
        let (menu, world) = Self.make()
        let menuMode = world.menuMode
        menu.open()
        #expect(world.worldHolds == 1)
        menu.route(.button(.accept))
        #expect(world.newGames == 1)
        #expect(!menuMode.isMenuMode)
    }

    @Test @MainActor
    func loadPageListsSavesAndBacksOut() {
        let (menu, world) = Self.make()
        world.saveRows = [SaveSlotRow(slot: "A", title: "A", detail: "", savedAt: Date())]
        menu.open()
        menu.route(.move(.down))
        menu.route(.move(.down))
        menu.route(.button(.accept))
        #expect(menu.snapshot.isLoadPageOpen)
        menu.route(.button(.cancel))
        #expect(!menu.snapshot.isLoadPageOpen)
        menu.route(.move(.down))
        menu.route(.button(.accept))
        #expect(world.quits == 1)
    }

    @Test @MainActor
    func withoutARendererTheEngineRowsStayInCharge() async {
        let (menu, world) = Self.make()
        menu.open()
        await menu.openWork?.value
        #expect(menu.movieEnabled)
        #expect(!menu.movieLoaded)
        #expect(menu.snapshot.movie.error == "No game data located.")
        menu.route(.button(.accept))
        #expect(world.newGames == 1)
    }

    @Test @MainActor
    func aMovieRequestRunsTheMatchingRow() {
        let (menu, world) = Self.make()
        menu.open()
        menu.apply(.credits)
        #expect(menu.isOpen)
        #expect(menu.snapshot.lastResult == "Credits: no game data")
        menu.apply(.quit)
        #expect(world.quits == 1)
        menu.apply(.new)
        #expect(world.newGames == 1)
        #expect(!menu.isOpen)
    }

    @Test @MainActor
    func theMoviesYesToTheNewQuestionStartsTheGame() {
        let (menu, world) = Self.make()
        menu.open()
        menu.apply(.startNewGame)
        #expect(world.newGames == 1)
        #expect(!menu.isOpen)
    }

    /// Without a game in progress Continue asks nothing; a new game makes one in progress.
    @Test @MainActor
    func continueAsksOnlyWhileAGameIsInProgress() async {
        let (menu, world) = Self.make()
        world.saveRows = [SaveSlotRow(
            slot: "Save1", title: "Save 1", detail: "", savedAt: Date(timeIntervalSince1970: 1)
        )]
        menu.open()
        #expect(!menu.gameStarted)
        menu.apply(.new)
        #expect(menu.gameStarted)
        menu.open()
        menu.apply(.resume)
        await menu.loadWork?.value
        #expect(world.loaded == ["Save1"], "without the movie the question is skipped")
        menu.open()
        menu.apply(.continueLastSaved)
        await menu.loadWork?.value
        #expect(world.loaded == ["Save1", "Save1"])
    }

    @Test @MainActor
    func quittingToTheMainMenuLeavesAGameInProgress() {
        let (menu, _) = Self.make()
        menu.openAfterGame()
        #expect(menu.isOpen)
        #expect(menu.gameStarted)
    }

    @Test func thePropertiesShowQuitAndContinueAndSkipTheLogin() {
        let flags = TitleMenuMovieBridge.menuProperties(hasSaves: true, version: "OpenSky")
        #expect(flags.count == 14)
        #expect(flags[0] == .boolean(true))
        #expect(flags[1] == .boolean(true))
        #expect(flags[2] == .string("OpenSky"))
        #expect(flags[9] == .boolean(true))
        #expect(flags.enumerated().filter { $0.element == .boolean(true) }.count == 3)
    }
}
