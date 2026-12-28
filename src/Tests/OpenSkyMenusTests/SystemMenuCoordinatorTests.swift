// The system menu shell over the real MenuModeController and a fake world.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import Testing

@MainActor
private final class FakeSystemMenuWorld: @MainActor SystemMenuWorld {
    var renderer: (any RendererPort)?
    var viewCamera: FreeFlyCamera?
    var uiScene = UIScene.empty
    var audioEnabled = true
    var quitCount = 0
    var mainMenuCount = 0
    var events: [MenuInputEvent] = []

    func quitApplication() {
        quitCount += 1
    }

    func quitToMainMenu() {
        mainMenuCount += 1
    }

    func handleMenuInput(_ event: MenuInputEvent) {
        events.append(event)
    }
}

@MainActor
final class FakeSaves: SaveGameService {
    var saveRows: [SaveSlotRow] = []
    var saved: [String?] = []
    var loaded: [String] = []
    var deleted: [String] = []
    var exports = 0
    var framePicture: SaveSlotPicture?
    var isLoadingDisabled = false
    var isSavingDisabled = false

    func refreshSaveRows() async -> [SaveSlotRow] {
        saveRows
    }

    func saveGame(slot: String?) async throws -> String {
        saved.append(slot)
        return slot ?? "Save\(saved.count)"
    }

    func loadGame(slot: String) async throws {
        loaded.append(slot)
    }

    func deleteSave(slot: String) async throws {
        deleted.append(slot)
    }

    func currentFramePicture() -> SaveSlotPicture? {
        framePicture
    }

    func exportSkyrimSave() async throws -> String {
        exports += 1
        return "OpenSky Export \(exports).ess"
    }
}

@MainActor
private final class FakeTopics: SystemMenuTopicSource {
    func systemMenuTopics(_ page: SystemMenuPage) -> [SystemMenuTopic] {
        page == .help
            ? [
                SystemMenuTopic(title: "Sprinting", text: "Hold Shift."),
                SystemMenuTopic(title: "Attack", text: "Click.")
            ]
            : [SystemMenuTopic(title: "Skyrim.esm", text: "")]
    }
}

@MainActor
private struct Harness {
    let menuMode = MenuModeController()
    let world = FakeSystemMenuWorld()
    let saves = FakeSaves()
    let settings = PlayerSettingsCoordinator(store: PlayerSettingsStore(persistence: nil))
    let menu: SystemMenuCoordinator

    init() {
        let movies = SWFMovieSource()
        menu = SystemMenuCoordinator(
            menuMode: menuMode, movies: movies, hud: HUDCoordinator(movies: movies),
            settings: settings, saves: saves, survival: nil, world: world
        )
    }

    func open(_ entry: SystemMenuEntry) {
        menu.open()
        menu.sendSelect(entry)
        menu.route(.button(.accept))
    }
}

@MainActor
extension SystemMenuCoordinator {
    fileprivate func sendSelect(_ entry: SystemMenuEntry) {
        model.select(entry)
    }

    fileprivate func showControls() {
        model.show(.controls)
    }
}

/// A menu whose movie the fake renderer starts, from a fixture with no Controls list.
/// The menu holds its world weakly, so the caller keeps it.
@MainActor
private func loadedMovieMenu(
    _ port: FakeRendererPort
) throws -> (menu: SystemMenuCoordinator, world: FakeSystemMenuWorld) {
    port.startsMenuMovies = true
    port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
    let world = FakeSystemMenuWorld()
    world.renderer = port
    let movies = try ImmediateMovies()
    let menu = SystemMenuCoordinator(
        menuMode: MenuModeController(), movies: movies, hud: HUDCoordinator(movies: movies),
        settings: PlayerSettingsCoordinator(store: PlayerSettingsStore(persistence: nil)),
        saves: FakeSaves(), survival: nil, world: world
    )
    return (menu, world)
}

struct SystemMenuCoordinatorTests {
    @Test @MainActor
    func aLoadedMovieReportsItsDiagnostics() throws {
        let port = try #require(FakeRendererPort())
        let (menu, world) = try loadedMovieMenu(port)
        defer { withExtendedLifetime(world) {} }
        #expect(menu.movieDiagnostics == nil)
        menu.open()
        #expect(menu.movieLoaded)
        let diagnostics = try #require(menu.movieDiagnostics)
        #expect(diagnostics.missingNames == diagnostics.missingNames.sorted())
        #expect(port.menuMovieStarts == 1)
    }

    @Test @MainActor
    func theMenuDrawsWithTheWorldsRenderer() throws {
        let harness = Harness()
        #expect(harness.menu.renderer == nil)
        let port = try #require(FakeRendererPort())
        harness.world.renderer = port
        #expect(harness.menu.renderer === port)
    }

    @Test @MainActor
    func openPushesTheStackAndRoutesInputToTheWorld() {
        let harness = Harness()
        harness.menu.open()
        #expect(harness.menu.isOpen)
        #expect(harness.menuMode.topMenu == SystemMenuCoordinator.identifier)
        #expect(harness.menuMode.isWorldSimPaused)
        #expect(harness.menuMode.inputConsumer === harness.world)

        harness.menu.close()
        #expect(!harness.menu.isOpen)
        #expect(!harness.menuMode.isMenuMode)
    }

    @Test @MainActor
    func acceptOnResumeCloses() {
        let harness = Harness()
        harness.menu.open()
        harness.menu.route(.button(.accept))
        #expect(!harness.menu.isOpen)
        #expect(!harness.menuMode.isMenuMode)
        #expect(harness.world.quitCount == 0)
    }

    @Test @MainActor
    func cancelOnTheMainPageLeavesTheMenuStack() {
        let harness = Harness()
        harness.menu.open()
        harness.menu.route(.button(.cancel))
        #expect(!harness.menu.isOpen)
        #expect(!harness.menuMode.isMenuMode)
        #expect(!harness.menuMode.isWorldSimPaused)
    }

    @Test @MainActor
    func quitAsksThenQuitsToDesktop() {
        let harness = Harness()
        harness.open(.quit)
        #expect(harness.menu.isOpen, "Quit asks first")
        #expect(harness.menu.snapshot.page.rows == ["Main Menu", "Desktop", "Cancel"])
        #expect(harness.menu.snapshot.page.selectedIndex == 2, "the safe option is selected")
        harness.menu.route(.move(.up))
        harness.menu.route(.button(.accept))
        #expect(!harness.menu.isOpen)
        #expect(harness.world.quitCount == 1)
        #expect(harness.world.mainMenuCount == 0)
    }

    @Test @MainActor
    func quitToMainMenuAndCancel() {
        let harness = Harness()
        harness.open(.quit)
        harness.menu.route(.button(.cancel))
        #expect(harness.menu.model.page == .main)
        harness.open(.quit)
        harness.menu.route(.move(.down))
        harness.menu.route(.button(.accept))
        #expect(harness.world.mainMenuCount == 1)
        #expect(harness.world.quitCount == 0)
    }

    @Test @MainActor
    func settingsPageStepsTheStore() {
        let harness = Harness()
        harness.open(.settings)
        #expect(harness.menu.snapshot.page.rows == ["Gameplay", "Display", "Audio"])
        harness.menu.route(.move(.up))
        harness.menu.route(.button(.accept))
        #expect(harness.menu.settingsPage.openGroup == .audio)
        harness.menu.route(.move(.left))
        #expect(harness.settings.store.value(.masterVolume) < 1)
        harness.menu.route(.button(.cancel))
        harness.menu.route(.button(.cancel))
        #expect(harness.menu.model.page == .main)
        #expect(harness.menu.isOpen)
    }

    @Test @MainActor
    func quicksaveWritesTheQuicksaveSlot() async {
        let harness = Harness()
        harness.open(.quicksave)
        #expect(harness.menu.lastMessage == "Saving")
        await harness.menu.saveWork?.value
        #expect(harness.saves.saved == [AutosavePolicy.quicksaveSlot])
        #expect(harness.menu.lastMessage == "Quicksave")
        #expect(harness.menu.isOpen)
    }

    @Test @MainActor
    func theQuicksaveKeyDoesNothingWhileSavingIsForbidden() {
        let harness = Harness()
        harness.saves.isSavingDisabled = true
        harness.menu.quicksave()
        #expect(harness.menu.saveWork == nil)
        #expect(harness.menu.lastMessage == nil)
    }

    @Test @MainActor
    func savePageWritesANewSlotAndAsksBeforeOverwriting() async {
        let harness = Harness()
        harness.saves.saveRows = [SaveSlotRow(
            slot: "Old", title: "Old", detail: "", savedAt: Date(timeIntervalSince1970: 1)
        )]
        harness.open(.save)
        harness.menu.route(.button(.accept))
        await harness.menu.saveWork?.value
        #expect(harness.saves.saved == [nil])
        harness.menu.route(.move(.down))
        harness.menu.route(.button(.accept))
        #expect(harness.saves.saved == [nil], "overwriting asks first")
        harness.menu.route(.move(.up))
        harness.menu.route(.button(.accept))
        await harness.menu.saveWork?.value
        #expect(harness.saves.saved == [nil, "Old"])
    }

    @Test @MainActor
    func savePageEndsWithTheSkyrimExportRow() async {
        let harness = Harness()
        harness.open(.save)
        #expect(harness.menu.saveLoadPage?.titles.last == SaveTexts.vanilla.exportSkyrim)
        #expect(harness.menu.snapshot.page.rows.last == SaveTexts.vanilla.exportSkyrim)
        harness.menu.route(.move(.up))
        harness.menu.route(.button(.accept))
        await harness.menu.saveWork?.value
        #expect(harness.saves.exports == 1)
        #expect(harness.saves.saved.isEmpty)
        #expect(harness.menu.lastMessage == "Exported")
    }

    @Test @MainActor
    func loadPageLoadsAndClosesAndDeleteAsks() async {
        let harness = Harness()
        harness.saves.saveRows = [SaveSlotRow(
            slot: "A", title: "A", detail: "", savedAt: Date(timeIntervalSince1970: 1)
        )]
        harness.open(.load)
        harness.menu.requestDeleteSelectedSave()
        harness.menu.route(.button(.accept))
        #expect(harness.saves.deleted.isEmpty, "No is selected first")
        harness.menu.requestDeleteSelectedSave()
        harness.menu.route(.move(.up))
        harness.menu.route(.button(.accept))
        await harness.menu.saveWork?.value
        #expect(harness.saves.deleted == ["A"])
        harness.menu.route(.button(.accept))
        #expect(harness.menu.lastMessage == "Loading")
        await harness.menu.saveWork?.value
        #expect(harness.saves.loaded == ["A"])
        #expect(!harness.menu.isOpen)
    }

    @Test @MainActor
    func inputWhileClosedIsIgnored() {
        let harness = Harness()
        harness.menu.route(.move(.down))
        #expect(harness.menu.model.selectedIndex == 0)
    }

    @Test @MainActor
    func movieWithoutGameDataDegradesToAReadout() {
        let harness = Harness()
        harness.menu.setMovieEnabled(true)
        #expect(harness.menu.movieError == nil, "a closed menu starts no movie")
        harness.menu.open()
        #expect(!harness.menu.movieLoaded)
        #expect(harness.menu.movieError == "No game data located.")
        #expect(harness.menu.snapshot.movieEnabled)
    }

    @Test @MainActor
    func dataRootIsLocatedOnce() {
        let harness = Harness()
        var calls = 0
        harness.menu.dataRoot.locate = {
            calls += 1
            return GameDataRoot(
                installURL: URL(filePath: "/tmp/Skyrim"),
                dataURL: URL(filePath: "/tmp/Skyrim/Data"),
                source: .userDefaults
            )
        }
        let snapshot = harness.menu.snapshot
        _ = harness.menu.snapshot
        #expect(calls == 1)
        #expect(snapshot.dataRootPath == "/tmp/Skyrim")
        #expect(snapshot.dataRootSource == "Settings")
    }

    @Test @MainActor
    func volumeGoesThroughTheSettingsStore() {
        let harness = Harness()
        harness.menu.masterVolume = 0.25
        #expect(harness.settings.store.value(.masterVolume) == 0.25)
        harness.world.audioEnabled = false
        #expect(!harness.menu.snapshot.audioEnabled)
    }

    @Test @MainActor
    func helpListsTheTopicsAndOpensOne() {
        let harness = Harness()
        let topics = FakeTopics()
        harness.menu.topicSource = topics
        harness.open(.help)
        #expect(harness.menu.model.page == .help)
        #expect(harness.menu.snapshot.page.rows == ["Attack", "Sprinting"])
        harness.menu.route(.move(.down))
        harness.menu.route(.button(.accept))
        #expect(harness.menu.snapshot.page.rows == ["Sprinting", "Hold Shift."])
        harness.menu.route(.button(.cancel))
        #expect(harness.menu.snapshot.page.rows == ["Attack", "Sprinting"])
        harness.menu.route(.button(.cancel))
        #expect(harness.menu.model.page == .main)
        #expect(harness.menu.isOpen, "leaving the page keeps the menu open")
    }

    @Test @MainActor
    func installedContentListsThePlugins() {
        let harness = Harness()
        let topics = FakeTopics()
        harness.menu.topicSource = topics
        harness.open(.installedContent)
        #expect(harness.menu.model.page == .installedContent)
        #expect(harness.menu.snapshot.page.rows == ["Skyrim.esm"])
    }

    @Test @MainActor
    func theMenuVolumeIsTheSettingsVolume() {
        let harness = Harness()
        harness.menu.masterVolume = 0.5
        #expect(harness.settings.masterVolume == 0.5)
        #expect(harness.menu.masterVolume == 0.5)
    }
}

@MainActor
extension SystemMenuCoordinatorTests {
    @Test
    func controlsPageTakesAGamepadButton() {
        let harness = Harness()
        harness.open(.controls)
        #expect(!harness.menu.captureGamepad(code: 0x1000), "not waiting yet")
        harness.menu.route(.button(.accept))
        #expect(harness.menu.captureGamepad(code: 0x1000))
        #expect(!harness.menu.isWaitingForKey)
        #expect(harness.settings.buttonName(forUserEvent: "Zoom In", gamepad: true) == nil)
        #expect(harness.settings.buttonName(forUserEvent: "Activate", gamepad: false) != nil)
    }
}

@MainActor
extension SystemMenuCoordinatorTests {
    /// The movie's own Quit list answers through the same quit paths.
    @Test func theMoviesQuitCallsLeaveTheGame() {
        let harness = Harness()
        harness.open(.quit)
        harness.menu.pendingMovieCalls = [.init(request: .quitToMainMenu, index: nil, text: nil)]
        harness.menu.answerMovieCalls()
        #expect(harness.world.mainMenuCount == 1)
        #expect(!harness.menu.isOpen)
        harness.open(.quit)
        harness.menu.pendingMovieCalls = [.init(request: .quitToDesktop, index: nil, text: nil)]
        harness.menu.answerMovieCalls()
        #expect(harness.world.quitCount == 1)
    }
}

/// The Controls page: the key wait and the readout of each row's key.
struct SystemMenuControlsTests {
    @Test @MainActor
    func controlsPageRebindsTheNextKey() {
        let harness = Harness()
        harness.open(.controls)
        #expect(harness.menu.snapshot.page.rows == harness.settings.controlsRows, "no movie")
        #expect(!harness.menu.movieMappingRows().isEmpty)
        harness.menu.route(.button(.accept))
        #expect(harness.menu.isWaitingForKey)
        #expect(harness.menu.captureKey(scanCode: 0x48))
        #expect(harness.settings.bindings.scanCode(for: .forward) == 0x48)
        #expect(!harness.menu.captureKey(scanCode: 0x11), "not waiting any more")
    }

    @Test @MainActor
    func controlsReadoutShowsTheWaitAndEachKey() throws {
        let harness = Harness()
        #expect(harness.menu.controls == nil, "closed")
        harness.open(.controls)
        harness.menu.route(.button(.accept))
        let waiting = try #require(harness.menu.controls)
        #expect(waiting.waitingForKey)
        #expect(waiting.rows.count == InputBindings.slots.count)
        _ = harness.menu.captureKey(scanCode: 0x48)
        let bound = try #require(harness.menu.controls)
        #expect(!bound.waitingForKey)
        let first = InputBindings.slots[0].event
        #expect(bound.rows.first == .init(action: first, key: harness.settings.keyName(0x48)))
    }

    /// The fixture movie has no Controls list, so the page reads empty, and the readout
    /// lists the rows the movie would.
    @Test @MainActor
    func aLoadedMovieReadsTheControlsListItDraws() throws {
        let port = try #require(FakeRendererPort())
        let (menu, world) = try loadedMovieMenu(port)
        defer { withExtendedLifetime(world) {} }
        menu.open()
        menu.showControls()
        #expect(menu.snapshot.page == SystemMenuPageSnapshot(rows: [], selectedIndex: -1))
        let controls = try #require(menu.controls)
        #expect(controls.rows.map(\.action) == menu.movieMappingRows().map(\.text))
    }
}
