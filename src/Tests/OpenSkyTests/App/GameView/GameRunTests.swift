// A run of the game starts and ends against a fake screen, as the Mac and the phone start
// it, and a second one can follow. Needs Metal 4.

import MetalKit
import OpenSkyAgentAdapters
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyLoading
@testable import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyPlay
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: OffscreenRendererFixture.hasMetal4Device)
)
struct GameRunTests {
    private final class FakeScreen: GameScreen {
        let viewBounds = CGRect(x: 0, y: 0, width: 64, height: 64)
        let drawableSize = CGSize(width: 64, height: 64)
        let benchmarkView: (any BenchmarkViewPort)? = nil
        private(set) var quits = 0

        func focusGame() {}
        func setMenuCursorFree(_: Bool) {}
        func placeCursor(_: SIMD2<Float>) {}
        func applyBindings(_: InputBindings) {}

        func quitGame() {
            quits += 1
        }
    }

    /// Every cell is empty ground without a record.
    nonisolated private final class VoidProvider: CellSceneProvider {
        func buildCell(
            at cell: CellCoordinate, state _: WorldStateSnapshot
        ) throws -> CellScene {
            throw CellSceneError.cellNotFound(
                worldspaceEditorID: "none", gridX: cell.x, gridY: cell.y
            )
        }

        func evict(droppingMeshKeys _: Set<String>, droppingTextureKeys _: Set<String>) {}
    }

    private static func view() throws -> MTKView {
        let device = try #require(OffscreenRendererFixture.device)
        return OffscreenRendererFixture.pausedView(device: device, width: 64, height: 64)
    }

    private static func run() -> GameRun {
        let run = GameRun()
        run.cellSession = CellSession(
            runner: SerialCellBuildRunner(provider: VoidProvider()),
            data: WorldDataStores(
                scriptFormIDResolver: FormIDResolver(pluginName: "Skyrim.esm", masters: [])
            )
        )
        return run
    }

    @Test func aSessionStartsAndEndsOnAScreen() throws {
        let screen = FakeScreen()
        let view = try Self.view()
        let run = Self.run()
        var starts = 0
        run.onSessionStart = { _ in starts += 1 }
        #expect(run.editedText == nil)
        run.touchMove = SIMD2(0, 1)
        #expect(run.touchMove == .zero, "no session takes input yet")

        try run.start(in: view, screen: screen)
        #expect(starts == 1)
        let session = try #require(run.session)
        run.touchMove = SIMD2(0, 1)
        #expect(session.menuRouter.monitor.touchMove == SIMD2(0, 1))

        session.quitApplication()
        #expect(screen.quits == 1)
        view.isPaused = false
        run.finish(in: view)
        #expect(view.isPaused)
    }

    /// A game that stayed in memory would leave no room for the next one on a phone.
    @Test func aFinishedGameIsFreedForTheNextOne() throws {
        let screen = FakeScreen()
        let view = try Self.view()
        weak var first: GameRun?
        weak var firstSession: GameSessionScope?
        try autoreleasepool {
            let run = Self.run()
            try run.start(in: view, screen: screen)
            run.finish(in: view)
            first = run
            firstSession = run.session
        }
        #expect(first == nil)
        #expect(firstSession == nil)
        let second = Self.run()
        try second.start(in: view, screen: screen)
        #expect(second.session != nil)
        second.finish(in: view)
    }

    @Test func aChangedSettingReachesTheRunningGame() throws {
        let view = try Self.view()
        let run = Self.run()
        let store = PlayerSettingsStore(persistence: nil)
        run.playerSettingsStore = store
        try run.start(in: view, screen: FakeScreen())
        defer { run.finish(in: view) }
        let renderer = try #require(run.renderer)
        let budget = renderer.textureStreaming.budgetBytes

        store.set(.waterDepth, to: 1)
        run.applyGraphicsSettings()
        #expect(renderer.waterDepth.enabled)
        run.relieve(.strong)
        #expect(!renderer.waterDepth.enabled)
        #expect(renderer.frameRateCap == 20)
        run.relieve(.none)
        #expect(renderer.waterDepth.enabled)
        #expect(renderer.textureStreaming.budgetBytes == budget)
    }

    @Test func aStartSaysWhatItWaitsFor() throws {
        let view = try Self.view()
        let run = Self.run()
        run.playerSettingsStore = PlayerSettingsStore(persistence: nil)
        #expect(run.loadingNotice == .starting)
        try run.start(in: view, screen: FakeScreen())
        defer { run.finish(in: view) }
        #expect(run.loadingNotice == .starting, "no frame drew yet")
        run.sessionStart.frameDidDraw()
        #expect(run.loadingNotice?.progress == 0)
        let session = try #require(run.session)
        session.streamer.isHeld = true
        #expect(run.loadingNotice == .loading)
    }

    /// The world takes memory and time that the title does not need.
    @Test func noWorldLoadsBehindTheTitle() throws {
        let view = try Self.view()
        let run = Self.run()
        run.playerSettingsStore = PlayerSettingsStore(persistence: nil)
        run.launch.startsAtTitleScreen = true
        try run.start(in: view, screen: FakeScreen())
        defer { run.finish(in: view) }
        #expect(run.session?.streamer.isHeld == true)
        run.sessionStart.frameDidDraw()
        #expect(run.loadingNotice == nil)
    }

    /// The title reads the save list beside the game, and a player can quit before it is read.
    @Test func aGameCanEndBeforeTheTitleReadItsSaves() async throws {
        let screen = FakeScreen()
        let view = try Self.view()
        weak var ended: GameSessionScope?
        var work: Task<Void, Never>?
        try autoreleasepool {
            let run = Self.run()
            run.playerSettingsStore = PlayerSettingsStore(persistence: nil)
            run.launch.startsAtTitleScreen = true
            try run.start(in: view, screen: screen)
            run.finish(in: view)
            ended = run.session
            work = run.session?.titleMenu.openWork
        }
        #expect(ended == nil)
        await work?.value
    }

    @Test func aMissingInstallIsNamed() throws {
        let run = GameRun()
        run.startupErrorMessage = "No game files"
        let view = try Self.view()
        #expect(throws: GameStartFailure(message: "No game files")) {
            try run.start(in: view, screen: FakeScreen())
        }
    }

    @Test func eachMenuHasAPlan() {
        #expect(TouchMenuPlan(menu: .mapMenu).style == .map)
        #expect(TouchMenuPlan(menu: .inventoryMenu).buttons.contains { $0.title == "Left hand" })
        let other = TouchMenuPlan(menu: MenuIdentifier("Training Menu"))
        #expect(other.style == .list)
        #expect(other.buttons.map(\.command) == [.action(.menuCancel)])
    }
}
