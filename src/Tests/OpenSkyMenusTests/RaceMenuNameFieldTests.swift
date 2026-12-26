// The race menu's name field after Done: the question's movie covers the menu's, so the field
// waits for the menu's movie to come back.

import OpenSkyActorsInterface
import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import Testing

/// Hands the movie over when the test says so.
@MainActor
private final class LateMovies: MenuMovieLoading {
    let isAvailable = true
    private let scene: SWFMovieScene
    private var waiting: [() -> Void] = []

    init(scene: SWFMovieScene) {
        self.scene = scene
    }

    func request(
        _: String, while isWanted: @escaping () -> Bool,
        then finish: @escaping (Result<SWFMovieScene, AssetLoadFailure>) -> Void
    ) {
        waiting.append { [scene] in
            if isWanted() {
                finish(.success(scene))
            }
        }
    }

    func deliver() {
        let due = waiting
        waiting = []
        due.forEach { $0() }
    }
}

@MainActor
struct RaceMenuNameFieldTests {
    private let world = FakeRaceMenuWorld()
    private let runtime: SWFMovieRuntime
    private let movies: LateMovies
    private let menu: RaceMenuCoordinator
    private let calls = CallLog()

    @MainActor
    private final class CallLog {
        var names: [String] = []
    }

    init() throws {
        let port = try #require(FakeRendererPort())
        port.startsMenuMovies = true
        runtime = try RaceMenuCoordinatorTests.panelMovie()
        port.swfRuntime = runtime
        world.port = port
        movies = try LateMovies(scene: ImmediateMovies(nameCharacters: "PrisoneAda").scene)
        menu = RaceMenuCoordinator(
            menuMode: MenuModeController(), movies: movies, hud: AnyLayerOwner(), world: world
        )
        for name in ["ShowTextEntry", "ShowTextEntryField"] {
            AS2Runtime.method(
                runtime.runtime, on: runtime.root.object, name: name
            ) { [calls] _ in
                MainActor.assumeIsolated { calls.names.append(name) }
                return .undefined
            }
        }
    }

    /// Opens the menu, confirms Done while the question covers the movie, and gives the
    /// layer back.
    private func answerQuestion() {
        menu.open(limited: false)
        movies.deliver()
        menu.route(.button(.xButton))
        menu.movie.layerCovered()
        world.pick(0)
        menu.movie.reclaimLayer()
    }

    private func fieldSends(_ name: String?) {
        menu.pendingMovieRequests = [.name(name)]
        menu.applyMovieRequests(renderer: nil)
    }

    @Test func theFieldShowsWhenTheMenusMovieIsBack() {
        answerQuestion()
        #expect(menu.isNamingToFinish)
        menu.tick(now: 0)
        #expect(calls.names.isEmpty, "the movie is not back yet")
        movies.deliver()
        menu.tick(now: 1)
        menu.tick(now: 2)
        #expect(calls.names == ["ShowTextEntry", "ShowTextEntryField"], "it shows once")
    }

    @Test func aPressBeforeTheFieldShowsAnswersNothing() {
        answerQuestion()
        menu.route(MenuPointerEvent(.pressed, location: SIMD2(1, 1), viewSize: SIMD2(9, 9)))
        menu.route(.button(.accept))
        #expect(menu.isNamingToFinish)
        movies.deliver()
        menu.route(.button(.accept))
        #expect(menu.isNamingToFinish, "an empty name is no answer")
        #expect(menu.type("Ada"))
        menu.route(.button(.accept))
        #expect(menu.isClosing)
    }

    @Test func theFieldsOwnButtonsAnswerIt() {
        answerQuestion()
        movies.deliver()
        menu.tick(now: 0)
        fieldSends("no!")
        #expect(menu.isOpen && !menu.isNamingToFinish && !menu.namesFieldPending)
        #expect(menu.model?.identity.name == "Prisoner")
        fieldSends("Ada")
        #expect(menu.model?.identity.name == "Prisoner", "the text of the fade out is late")

        menu.route(.button(.xButton))
        world.pick(0)
        fieldSends(nil)
        #expect(menu.isOpen && !menu.isNamingToFinish)
        menu.route(.button(.xButton))
        world.pick(0)
        fieldSends("Ada")
        #expect(menu.isClosing)
        #expect(menu.model?.identity.name == "Ada")
    }

    @Test func theFieldStartsEmptyAndHoldsTwentySixCharacters() {
        answerQuestion()
        #expect(menu.typedName.isEmpty)
        #expect(menu.type("\u{F702}\t" + String(repeating: "a", count: 30)))
        #expect(menu.typedName == String(repeating: "a", count: 26))
    }

    @Test func aHeldEraseKeyErasesAgainAfterADelay() {
        answerQuestion()
        movies.deliver()
        menu.tick(now: 0)
        #expect(menu.type("Adalbert"))
        menu.holdErase(true)
        menu.tick(now: 1)
        menu.tick(now: 1.29)
        #expect(menu.typedName == "Adalbert")
        menu.tick(now: 1.37)
        #expect(menu.typedName == "Adalbe")
        menu.holdErase(false)
        menu.tick(now: 3)
        #expect(menu.typedName == "Adalbe")
    }

    @Test func keysTypeWhatTheirCapsShow() {
        #expect(DirectInputKeyCodes.typedText(0x12) == "e")
        #expect(DirectInputKeyCodes.typedText(0x03) == "2")
        #expect(DirectInputKeyCodes.typedText(0x39) == " ")
        #expect(DirectInputKeyCodes.typedText(0x0E) == "\u{8}")
        #expect(DirectInputKeyCodes.typedText(0x1C) == nil)
    }
}
