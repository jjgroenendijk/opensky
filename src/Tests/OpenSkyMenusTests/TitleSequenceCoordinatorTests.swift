// MQ101 names the opening titles "Sequence1" to "Sequence4"; `titles.swf` names its clips
// in lower case, and plays one only while the titles are shown.

import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import Testing

@MainActor
struct TitleSequenceCoordinatorTests {
    @Test func aSequenceNameFindsItsClipWithoutCase() {
        #expect(TitleSequenceClip.path(for: "Sequence1") == "_root.sequence1")
        #expect(TitleSequenceClip.path(for: "SEQUENCE4") == "_root.sequence4")
        #expect(TitleSequenceClip.path(for: "Sequence5") == nil)
        #expect(TitleSequenceClip.path(for: "") == nil)
    }

    @Test func aClipPlaysOnlyWhileTheTitlesAreShown() {
        let titles = TitleSequenceCoordinator(movies: nil) { nil }
        #expect(!titles.start("Sequence1"))
        titles.show(true)
        #expect(titles.isShown)
        #expect(titles.start("Sequence2"))
        #expect(titles.lastSequence == "sequence2")
        #expect(!titles.start("Sequence9"))
        titles.show(false)
        #expect(!titles.isShown)
        #expect(!titles.start("Sequence3"))
    }

    /// The titles tick from the clock; without a loaded movie a tick does nothing.
    @Test func aTickBeforeTheMovieLoadsDoesNothing() {
        let titles = TitleSequenceCoordinator(movies: nil) { nil }
        titles.show(true)
        titles.tick(now: 1)
        titles.tick(now: 2)
        #expect(!titles.isLoaded)
        #expect(titles.isShown)
    }

    /// Four frames of 0.5 s count as 1/6 s each, so the titles last longer on a slow
    /// machine: 20 movie frames, not 60.
    @Test func aSlowFrameMovesTheTitlesByTheCappedTime() throws {
        let port = try #require(FakeRendererPort())
        port.swfOverlayRuntime = try SWFRuntimeFixture
            .started(tags: [SWFDisplayFixture.showFrameTag])
        let titles = try TitleSequenceCoordinator(movies: ImmediateMovies()) { port }
        titles.frameClock = FrameSimClock(maxDelta: FrameSimClock.simulationFrameCap)
        titles.show(true)
        for frame in 0 ... 4 {
            titles.tick(now: Double(frame) / 2)
        }
        let rate = Double(port.swfOverlayRuntime?.movie.frameRate ?? 0)
        #expect(abs(Double(port.swfOverlayAdvances) - rate * 4 / 6) <= 1)
    }
}
