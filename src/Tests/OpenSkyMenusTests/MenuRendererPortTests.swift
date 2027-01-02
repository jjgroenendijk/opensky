// Menu code that reaches the renderer only through its port, over a fake port, so it
// runs on a runner without Metal 4.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import Testing

/// Hands every request the same one-frame movie at once.
@MainActor
final class ImmediateMovies: MenuMovieLoading {
    let scene: SWFMovieScene
    private(set) var paths: [String] = []

    var isAvailable: Bool {
        true
    }

    init(nameCharacters: String? = nil) throws {
        var scene = try SWFMovieScene(
            movie: SWFDisplayFixture
                .movie(tags: [SWFDisplayFixture.showFrameTag])
        )
        scene.validNameCharacters = nameCharacters
        self.scene = scene
    }

    func request(
        _ path: String,
        while isWanted: @escaping () -> Bool,
        then use: @escaping (Result<SWFMovieScene, AssetLoadFailure>) -> Void
    ) {
        paths.append(path)
        guard isWanted() else { return }
        use(.success(scene))
    }
}

@MainActor
private final class LayerHolder: MenuLayerHolder {
    func reclaimLayer() {}
    func layerCovered() {}
}

@MainActor
struct MenuRendererPortTests {
    @Test func eachListBridgeSendsAKeyDownAndUpThroughThePort() throws {
        let port = try #require(FakeRendererPort())
        #expect(try InventoryMenuMovieBridge.send(.button(.accept), renderer: port) == false)
        #expect(try ContainerMenuMovieBridge.send(.move(.up), renderer: port) == false)
        #expect(try DialogueMenuMovieBridge.send(.button(.cancel), renderer: port) == false)
        #expect(port.swfInputs.count == 6)
        #expect(try DialogueMenuMovieBridge.send(.move(.left), renderer: port) == false)
        #expect(port.swfInputs.count == 6)
    }

    @Test func theSystemBridgeAsksTheRunningMovie() throws {
        let port = try #require(FakeRendererPort())
        #expect(try SystemMenuMovieBridge.send(.button(.accept), renderer: port) == false)
        port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        #expect(try SystemMenuMovieBridge.send(.button(.accept), renderer: port) == false)
    }

    @Test func anOverlayTheRendererRefusesStaysUnloaded() throws {
        let port = try #require(FakeRendererPort())
        let overlay = try MenuMovieOverlay(movies: ImmediateMovies()) { port }
        var activations = 0
        overlay.start(path: "Interface/Overlay.swf") { _ in activations += 1 }
        #expect(port.swfOverlays.count == 1)
        #expect(!overlay.isLoaded)
        #expect(activations == 0)
    }

    /// A 24-frame movie runs 6 frames in 0.25 s, whatever the render rate.
    @Test func anOverlayStepsAtItsOwnFrameRate() throws {
        let port = try #require(FakeRendererPort())
        port.swfOverlayRuntime = try SWFRuntimeFixture
            .started(tags: [SWFDisplayFixture.showFrameTag])
        let overlay = try MenuMovieOverlay(movies: ImmediateMovies()) { port }
        overlay.start(path: "Interface/Overlay.swf") { _ in }
        #expect(overlay.isLoaded)
        overlay.tick(now: 10)
        for frame in 1 ... 15 {
            overlay.tick(now: 10 + Double(frame) / 60)
        }
        #expect(port.swfOverlayAdvances == 6)
        overlay.step()
        #expect(port.swfOverlayAdvances == 7)
    }

    /// The opening titles start while the loading movie still fades out.
    @Test func aMenuLeavesTheMovieOfAnotherMenuAlone() throws {
        let port = try #require(FakeRendererPort())
        let runtime = { try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag]) }
        let loading = try MenuMovieOverlay(movies: ImmediateMovies()) { port }
        let titles = try MenuMovieOverlay(movies: ImmediateMovies()) { port }
        port.swfOverlayRuntime = try runtime()
        loading.start(path: "Interface/Loading.swf") { _ in }
        port.swfOverlayRuntime = try runtime()
        titles.start(path: "Interface/Titles.swf") { _ in }
        #expect(!loading.isLoaded)
        #expect(titles.isLoaded)
        let updates = port.overlayUpdates
        loading.step()
        loading.update { _ in }
        loading.stop()
        #expect(port.swfOverlayAdvances == 0)
        #expect(port.overlayUpdates == updates)
        #expect(port.swfOverlays.count == 2, "the titles were cleared")
        titles.stop()
        #expect(port.swfOverlays.count == 3)
        #expect(!titles.isLoaded)
    }

    @Test func theHUDStartsAndRepublishesThroughThePort() throws {
        let port = try #require(FakeRendererPort())
        let harness = try HUDMovieBridgeTests.makeRuntime()
        port.swfHUDRuntime = harness.runtime
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = try HUDCoordinator(movies: ImmediateMovies(), world: world)
        hud.start()
        #expect(hud.isLoaded)
        #expect(port.swfHUDScenes.count == 1)
        let published = harness.log.calls["SetCrosshairEnabled"]?.count ?? 0
        #expect(published > 0)
        hud.update { $0.crosshairEnabled = false }
        #expect(harness.log.calls["SetCrosshairEnabled"]?.count == published + 1)
    }

    @Test func aNewActivateKeyChangesThePictureOnce() throws {
        let port = try #require(FakeRendererPort())
        let harness = try HUDMovieBridgeTests.makeRuntime()
        let name = "RefreshActivateButtonArt"
        AS2Runtime.method(
            harness.runtime.runtime, on: harness.target.object, name: name
        ) { context in
            harness.log.append(name, arguments: context.arguments)
            return .undefined
        }
        port.swfHUDRuntime = harness.runtime
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = try HUDCoordinator(movies: ImmediateMovies(), world: world)
        hud.buttonName = { _, gamepad in gamepad ? "360_A" : "E" }
        hud.start()
        hud.updateFrame()
        #expect(harness.log.calls[name] == [[.string("E")]])
        port.swfGamepadCount = 1
        hud.updateFrame()
        hud.updateFrame()
        #expect(harness.log.calls[name] == [[.string("E")], [.string("360_A")]])
    }

    /// A menu takes the menu layer; the HUD stays loaded under it in the menu's mode.
    @Test func theHUDStaysUnderAMenuInItsMode() throws {
        let port = try #require(FakeRendererPort())
        let harness = try HUDMovieBridgeTests.makeRuntime()
        port.swfHUDRuntime = harness.runtime
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = try HUDCoordinator(movies: ImmediateMovies(), world: world)
        hud.start()
        hud.takeLayer(for: LayerHolder())
        #expect(hud.isLoaded)
        hud.updatePlayerModes(HUDModeInputs(menus: [.inventoryMenu]))
        #expect(hud.shownModes == [.inventory])
        hud.updatePlayerModes(HUDModeInputs())
        #expect(hud.shownModes.isEmpty)
        hud.setCovered(true)
        #expect(port.swfHUDHidden)
        hud.setCovered(false)
        #expect(!port.swfHUDHidden)
    }

    /// The title screen hides the HUD layer; the HUD movie answers key art and runs by time.
    /// The HUD coordinator holds its world weakly, so the test keeps it.
    private struct StartedHUD {
        let hud: HUDCoordinator
        let port: FakeRendererPort
        let world: FakeSWFLayerWorld
        let runtime: SWFMovieRuntime
    }

    private func startedHUD() throws -> StartedHUD {
        let port = try #require(FakeRendererPort())
        let harness = try HUDMovieBridgeTests.makeRuntime()
        port.swfHUDRuntime = harness.runtime
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = try HUDCoordinator(movies: ImmediateMovies(), world: world)
        hud.buttonName = { event, gamepad in gamepad ? nil : "\(event)Art" }
        hud.start()
        hud.takeLayer(for: LayerHolder())
        return StartedHUD(hud: hud, port: port, world: world, runtime: harness.runtime)
    }

    @Test func theHUDLayerHidesUnderTheTitle() throws {
        let started = try startedHUD()
        #expect(started.world.renderer != nil)
        started.hud.setUnderTitle(true)
        #expect(started.port.swfHUDHidden)
        started.hud.setUnderTitle(false)
        #expect(!started.port.swfHUDHidden)
    }

    @Test func aHUDHintAsksForTheKeyArt() throws {
        let started = try startedHUD()
        let art = started.runtime.callHost("GetButtonFromUserEvent", arguments: [.string("Look")])
        #expect(art == .string("LookArt"))
    }

    @Test func theHUDMovieRunsItsOwnTimeline() throws {
        let started = try startedHUD()
        let before = started.runtime.tickCount
        started.hud.tick(now: 0)
        started.hud.tick(now: 1)
        // One second is many movie frames, but one update moves at most 1/24 s.
        #expect(started.runtime.tickCount > before)
    }

    @Test func aHUDWithoutAMovieLoaderFailsThroughThePort() throws {
        let port = try #require(FakeRendererPort())
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = HUDCoordinator(movies: SWFMovieSource(), world: world)
        hud.start()
        #expect(!hud.isLoaded)
        #expect(hud.loadError == String(describing: HUDMovieError.movieLoaderUnavailable))
    }

    @Test func theSkillsMenuPublishesOnlyWithAModel() throws {
        let port = try #require(FakeRendererPort())
        port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        let menu = SkillsMenuCoordinator(menuMode: MenuModeController())
        menu.publish(renderer: port)
        #expect(port.overlayUpdates == 0)
        menu.model = SkillsMenuModel(
            player: SkillsMenuModelTests.player(picks: 1), skills: SkillsMenuModelTests.allSkills
        )
        menu.publish(renderer: port)
        #expect(port.overlayUpdates == (menu.model?.page == .levelUp ? 1 : 0))
    }

    /// A close that waits for the perk sky's outro starts no level-up movie again.
    @Test func aClosingSkillsMenuStartsNoLevelUpMovie() {
        let menu = SkillsMenuCoordinator(menuMode: MenuModeController())
        menu.model = SkillsMenuModel(
            player: SkillsMenuModelTests.player(picks: 1), skills: SkillsMenuModelTests.allSkills
        )
        menu.isClosing = true
        menu.syncMovie()
        #expect(!menu.levelUpShown)
        menu.isClosing = false
        menu.syncMovie()
        #expect(menu.levelUpShown)
    }
}
