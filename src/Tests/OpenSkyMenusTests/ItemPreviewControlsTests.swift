// How an item menu shows, turns, and zooms its 3D item, and what the movie hears of it.

import OpenSkyEngineTesting
import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import simd
import Testing

@MainActor
struct ItemPreviewControlsTests {
    private struct Menu {
        let port: FakeRendererPort
        let runtime: SWFMovieRuntime
        let log: MenuMovieCallLog
        let movie: MenuMovieSession
        let controls: ItemPreviewControls
    }

    /// An open menu with a running movie.
    private static func menu(_ style: ItemPreviewStyle = .items) throws -> Menu {
        let port = try #require(FakeRendererPort())
        let runtime = try MenuMovieCallLog.emptyRuntime()
        port.startsMenuMovies = true
        port.swfRuntime = runtime
        let movies = try ImmediateMovies()
        let movie = MenuMovieSession(
            movies: movies, hud: HUDCoordinator(movies: movies), label: "test"
        ) { port }
        movie.start(MenuMovie(path: "interface/test.swf"))
        #expect(movie.isLoaded)
        let controls = ItemPreviewControls(
            presenter: InventoryItemPreviewPresenterTests.presenter(style: style)
        ) { ItemPreviewLook(sensitivity: 0.5, invertsTilt: false) }
        controls.menuOpened()
        return Menu(
            port: port, runtime: runtime,
            log: MenuMovieCallLog(runtime: runtime, names: ["ToggleMenuFade", "ItemRotating"]),
            movie: movie, controls: controls
        )
    }

    private static func tick(
        _ menu: Menu, at now: Double, model: ItemPreviewModel? = ItemPreviewModel(path: "a.nif"),
        reportsTurns: Bool = false
    ) {
        menu.controls.tick(
            now: now, model: model, movie: menu.movie, renderer: menu.port,
            reportsTurns: reportsTurns
        )
    }

    @Test func theMovieHidesTheItemUntilTheMenuOpensAgain() throws {
        let menu = try Self.menu()
        Self.tick(menu, at: 0)
        #expect(menu.port.isBookModelShown)
        menu.controls.movieShowsItem = false
        Self.tick(menu, at: 1)
        #expect(!menu.port.isBookModelShown)
        menu.controls.menuOpened()
        Self.tick(menu, at: 2)
        #expect(menu.port.isBookModelShown)
        menu.controls.menuClosed(renderer: menu.port)
        #expect(!menu.port.isBookModelShown)
        // Without a movie the selected row's model always shows.
        menu.controls.movieShowsItem = false
        menu.movie.stop()
        Self.tick(menu, at: 3)
        #expect(menu.port.isBookModelShown)
    }

    /// Only the inventory's movie hears of the turns.
    @Test func aHeldItemTurnsAndTheMovieHearsOfIt() throws {
        let menu = try Self.menu()
        Self.tick(menu, at: 0)
        menu.controls.drag(right: 10, down: 0)
        #expect(menu.controls.presenter.preview.turn == InventoryItemPreview.unturned)
        menu.controls.presenter.preview.isHeld = true
        menu.controls.drag(right: 10, down: 0)
        #expect(menu.controls.presenter.preview.turn != InventoryItemPreview.unturned)
        Self.tick(menu, at: 1)
        #expect(menu.log.names.isEmpty)
        menu.controls.lookStick(SIMD2(1, 0))
        Self.tick(menu, at: 2, reportsTurns: true)
        #expect(menu.log.names == ["ItemRotating"])
    }

    @Test func aZoomFadesTheMenuAndKeepsItsKeys() throws {
        let menu = try Self.menu()
        menu.controls.switchZoom(movie: menu.movie)
        #expect(menu.log.names.isEmpty, "no model shows yet")
        Self.tick(menu, at: 0)
        #expect(!menu.controls.zoomTakes(.button(.cancel), movie: menu.movie))
        menu.controls.switchZoom(movie: menu.movie)
        #expect(menu.log.names == ["ToggleMenuFade"])
        #expect(menu.controls.isZooming)
        #expect(menu.controls.zoomTakes(.move(.up), movie: menu.movie))
        #expect(!menu.controls.turnWheel(steps: 1, movie: menu.movie))
        Self.tick(menu, at: 1)
        #expect(menu.controls.presenter.readout?.zoom == 1)
        #expect(menu.controls.zoomTakes(.move(.up), movie: menu.movie))
        #expect(!menu.controls.isZooming)
        #expect(menu.controls.zoomTakes(.button(.cancel), movie: menu.movie))
        #expect(menu.log.names.count == 2)
        Self.tick(menu, at: 2)
        #expect(menu.controls.presenter.readout?.zoom == 0)
        menu.controls.zoom(wheelStep: -1, movie: menu.movie)
        #expect(!menu.controls.isZooming)
        menu.controls.zoom(wheelStep: 1, movie: menu.movie)
        #expect(menu.controls.isZooming)
    }

    @Test func aFadedOutMenuTakesNoKeys() throws {
        let menu = try Self.menu()
        let root = SWFDisplayObject(content: .clip(nil))
        root.name = String(InventoryMenuMovieBridge.menuPath.dropFirst())
        menu.runtime.root.addChild(root, atDepth: 1)
        root.object.assign(.boolean(false), for: "bFadedIn")
        #expect(menu.controls.zoomTakes(.button(.cancel), movie: menu.movie))
        root.object.assign(.boolean(true), for: "bFadedIn")
        #expect(!menu.controls.zoomTakes(.button(.cancel), movie: menu.movie))
    }

    @Test func aTrackpadsPartStepsAddUp() throws {
        let menu = try Self.menu()
        #expect(!menu.controls.turnWheel(steps: 0.6, movie: menu.movie))
        #expect(menu.controls.turnWheel(steps: 0.6, movie: menu.movie))
        #expect(!menu.controls.turnWheel(steps: 0.6, movie: menu.movie))
    }

    @Test func theCraftingMenusTurnTheItemButDoNotZoomIt() throws {
        let menu = try Self.menu(.crafting)
        Self.tick(menu, at: 0)
        menu.controls.switchZoom(movie: menu.movie)
        #expect(!menu.controls.isZooming)
        #expect(!menu.controls.zoomTakes(.button(.cancel), movie: menu.movie))
        menu.controls.lookStick(SIMD2(1, 0))
        Self.tick(menu, at: 1)
        #expect(menu.controls.presenter.preview.turn != InventoryItemPreview.unturned)
        #expect(!menu.port.isBookModelUnderMenu)
        #expect(menu.port.bookModelLights.count == 1)
    }

    /// An effect of the enchanting menu stands still under the movie, with the light.
    @Test func anEffectModelHasItsOwnStyleForAsLongAsItShows() throws {
        let menu = try Self.menu(.crafting)
        Self.tick(menu, at: 0, model: ItemPreviewModel(path: "b.nif", style: .effect))
        #expect(menu.port.isBookModelUnderMenu)
        #expect(menu.port.bookModelLights.count == 1)
        menu.controls.lookStick(SIMD2(1, 0))
        Self.tick(menu, at: 1, model: ItemPreviewModel(path: "b.nif", style: .effect))
        #expect(menu.controls.presenter.preview.turn == InventoryItemPreview.unturned)
        Self.tick(menu, at: 2)
        #expect(!menu.port.isBookModelUnderMenu)
        #expect(menu.controls.presenter.style == .crafting)
    }
}

extension ItemPreviewControlsTests {
    /// The item leaves the screen under a book, and comes back with its turn and zoom.
    @Test func aBookPutsTheItemAwayForAWhile() throws {
        let menu = try Self.menu()
        Self.tick(menu, at: 0)
        menu.controls.presenter.preview.isHeld = true
        menu.controls.putAway(renderer: menu.port)
        #expect(!menu.port.isBookModelShown)
        #expect(!menu.controls.presenter.preview.isHeld)
        Self.tick(menu, at: 1)
        #expect(menu.port.isBookModelShown)
    }
}
