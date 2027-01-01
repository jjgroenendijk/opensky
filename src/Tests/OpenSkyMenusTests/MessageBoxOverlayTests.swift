// The game's movie draws the message box. The overlay text draws it only once the movie
// has failed, so a script that waits for a button never waits on an unseen box.

import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import Testing

/// Holds each request until the test answers it.
@MainActor
final class WaitingMovies: MenuMovieLoading {
    private var use: ((Result<SWFMovieScene, AssetLoadFailure>) -> Void)?

    var isAvailable: Bool {
        true
    }

    func request(
        _ path: String,
        while isWanted: @escaping () -> Bool,
        then use: @escaping (Result<SWFMovieScene, AssetLoadFailure>) -> Void
    ) {
        self.use = use
    }

    func answer(_ result: Result<SWFMovieScene, AssetLoadFailure>) {
        use?(result)
    }
}

@MainActor
struct MessageBoxOverlayTests {
    private let world = MessageCoordinatorTests.world()
    private let movies = WaitingMovies()
    private let messages: MessageCoordinator

    init() throws {
        let port = try #require(FakeRendererPort())
        port.startsMenuMovies = true
        port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        world.renderer = port
        messages = MessageCoordinator(
            menuMode: MenuModeController(), movies: movies,
            hud: HUDCoordinator(movies: movies), world: world
        )
        _ = messages.showMessage(MessageCoordinatorTests.question, arguments: [])
    }

    @Test func aLoadingMovieShowsNoOverlayAndTheMovieTakesTheBox() throws {
        messages.tick(time: 0)
        #expect(world.uiScene.nodes.isEmpty)
        try movies.answer(.success(SWFMovieScene(
            movie: SWFDisplayFixture.movie(tags: [SWFDisplayFixture.showFrameTag])
        )))
        #expect(messages.movie.isLoaded)
        messages.tick(time: 1)
        #expect(world.uiScene.nodes.isEmpty)
    }

    @Test func aFailedMovieLeavesTheBoxToTheOverlay() {
        movies.answer(.failure(AssetLoadFailure(reason: "no such movie")))
        #expect(world.uiScene.nodes.isEmpty)
        messages.tick(time: 0)
        #expect(!world.uiScene.nodes.isEmpty)
        messages.choose(row: 0)
        #expect(world.uiScene.nodes.isEmpty)
        #expect(world.answers.map(\.1) == [0])
    }

    @Test func withoutGameDataTheOverlayShowsAtOnce() {
        let bare = MessageCoordinatorTests.world()
        let messages = MessageCoordinator(menuMode: MenuModeController(), world: bare)
        _ = messages.showMessage(MessageCoordinatorTests.question, arguments: [])
        #expect(!bare.uiScene.nodes.isEmpty)
    }

    /// With keyboard and mouse no button has the focus, so these keys answer nothing.
    @Test func withoutAGamepadNoMenuKeyAnswers() {
        for event: MenuInputEvent in [
            .move(.right), .button(.accept), .activate, .button(.cancel), .move(.down)
        ] {
            messages.route(event)
        }
        #expect(messages.boxes.isOpen)
        #expect(messages.presentation?.selection == nil)
        #expect(!messages.press(letter: "y"), "the movie is not loaded yet")
        messages.choose(row: 1)
        #expect(world.answers.map(\.1) == [2])
    }
}
