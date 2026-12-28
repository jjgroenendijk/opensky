// The HUD shell without a renderer, and its load failure with one.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import Testing

@MainActor
final class FakeSWFLayerWorld: SWFLayerWorld {
    var renderer: (any RendererPort)?

    /// A renderer without a session draws what its frame input holds.
    var viewCamera: FreeFlyCamera? {
        renderer?.frameInput.view
    }

    var uiScene: UIScene {
        get { renderer?.frameInput.ui ?? .empty }
        set { renderer?.frameInput.ui = newValue }
    }

    init(renderer: (any RendererPort)? = nil) {
        self.renderer = renderer
    }
}

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct HUDCoordinatorTests {
    private static let canvas = OffscreenCanvas(width: 64, height: 64, shaders: .packageFixture)

    @Test @MainActor
    func newTargetMarksPromptAndMarkersForTheNextFrame() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.updateTarget(HUDCoreTests.target())
        #expect(hud.interactionTarget?.interaction.reference == FormID(1))
        #expect(hud.sync.promptNeedsUpdate)
        #expect(hud.sync.markersNeedUpdate)
        #expect(hud.effectivePrompt == "Open\nTest Door")
    }

    @Test @MainActor
    func onlyAnAutomaticDoorsLineShowsWhileActivateIsLocked() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        let door = HUDCoreTests.target()
        hud.setActivateLocked(true)
        hud.updateTarget(door)
        #expect(hud.effectivePrompt == nil)

        var interaction = door.interaction
        interaction.isAutomaticDoor = true
        hud.updateTarget(InteractionTarget(
            interaction: interaction, hitPosition: door.hitPosition, distance: 0
        ))
        #expect(hud.doorLine == "Open Test Door")
        #expect(hud.effectivePrompt == "Open Test Door")
    }

    @Test @MainActor
    func aPresentedSubtitleStaysUntilItIsCleared() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.presentSubtitle("Hello there.")
        #expect(hud.shownSubtitle == "Hello there.")
        hud.presentSubtitle(nil)
        #expect(hud.shownSubtitle == nil)
    }

    @Test @MainActor
    func sameTargetAgainChangesNothing() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.updateTarget(HUDCoreTests.target())
        hud.updateTarget(HUDCoreTests.target())
        #expect(!hud.sync.promptNeedsUpdate)
        #expect(!hud.sync.markersNeedUpdate)
    }

    @Test @MainActor
    func panelChangesClampTheScaleWithoutARenderer() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.update { $0.scale = 9 }
        hud.update { $0.promptEnabled = false }
        #expect(hud.settings.scale == 2)
        hud.updateTarget(HUDCoreTests.target())
        #expect(hud.controlSnapshot.prompt == nil)
        #expect(hud.controlSnapshot.scale == 2)
        #expect(hud.controlSnapshot.cameraHeading == nil)
    }

    @Test @MainActor
    func cartModeOutlivesThePlayerModes() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.setCartMode(true)
        hud.updatePlayerModes(HUDModeInputs(sneaking: true))
        #expect(hud.isCartMode)
        #expect(hud.modeInputs.sneaking)
        hud.setCartMode(false)
        #expect(!hud.isCartMode)
        #expect(hud.shownModes.isEmpty)
    }

    @Test @MainActor
    func startWithoutARendererDoesNothing() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.start()
        #expect(!hud.isLoaded)
        #expect(hud.loadError == nil)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device)) @MainActor
    func startWithoutGameDataReportsTheMissingLoader() throws {
        let world = try FakeSWFLayerWorld(renderer: Self.canvas.makeRenderer())
        let hud = HUDCoordinator(movies: SWFMovieSource(), world: world)
        hud.start()
        #expect(!hud.isLoaded)
        #expect(hud.loadError == String(describing: HUDMovieError.movieLoaderUnavailable))
        #expect(hud.controlSnapshot.cameraHeading != nil)
    }
}
