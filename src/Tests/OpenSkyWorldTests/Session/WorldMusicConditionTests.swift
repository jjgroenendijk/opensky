// Track conditions, nested palettes, and loops of the music director
// (docs/skyrim/audio/music.md#playlists). Offline rendering only.

@testable import OpenSkyAudio
import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import Testing

@MainActor
struct WorldMusicConditionTests {
    /// The condition function that a test makes fail.
    private static let failing: UInt16 = 14

    @MainActor
    private struct Setup {
        let engine: WorldAudioEngine
        let director: WorldMusicDirector

        init(types: [MusicFixture.TypeSpec], tracks: [MusicFixture.TrackSpec]) throws {
            engine = try MusicDirectorFixture.makeRunningEngine()
            director = MusicDirectorFixture.makeDirector(
                engine: engine, musicStore: MusicFixture.makeStore(types: types, tracks: tracks)
            )
            director.conditionsPass = { conditions in
                conditions.allSatisfy { $0.functionIndex != WorldMusicConditionTests.failing }
            }
        }

        var names: [String] {
            engine.sources.map(\.name)
        }

        func play(_ type: UInt32) {
            director.handleMusicContext(MusicFixture.context(cellMusicType: type))
        }

        func endTracks() {
            engine.sources.map(\.id).forEach { engine.stopSource(id: $0) }
            director.tick(deltaTime: 0.01)
        }
    }

    private static func track(
        _ id: UInt32, _ name: String, fails: Bool = false
    ) -> MusicFixture.TrackSpec {
        var track = MusicFixture.TrackSpec(formID: id, file: "Music\\\(name).xwm")
        track.conditions = fails ? [failing] : [1]
        return track
    }

    private static func palette(
        _ id: UInt32, _ children: [UInt32], duration: Float, fadeOut: Float
    ) -> MusicFixture.TrackSpec {
        MusicFixture.TrackSpec(
            formID: id, type: MusicFixture.paletteTag, children: children,
            duration: duration, fadeOut: fadeOut
        )
    }

    @Test func aTrackWhoseConditionsFailDoesNotPlay() throws {
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, flags: 0x000C, tracks: [0x100, 0x101])],
            tracks: [Self.track(0x100, "a", fails: true), Self.track(0x101, "b")]
        )
        setup.play(0x20)
        #expect(setup.names == ["music\\b.xwm"])
        setup.endTracks()
        #expect(setup.names.isEmpty, "every eligible track has played")
        setup.director.tick(deltaTime: 1)
        #expect(setup.names.isEmpty)
        #expect(setup.director.currentStateName == "exploration", "the type stays on top")
    }

    /// Without "Cycle Tracks" a lone track repeats while its conditions pass.
    @Test func aConditionedLoneTrackIsPickedAgain() throws {
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, tracks: [0x100])],
            tracks: [Self.track(0x100, "a")]
        )
        setup.play(0x20)
        #expect(setup.engine.sources.first?.loops == false)
        setup.endTracks()
        #expect(setup.names == ["music\\a.xwm"])
        setup.director.conditionsPass = { _ in false }
        setup.endTracks()
        #expect(setup.names.isEmpty)
    }

    @Test func aPaletteChildWhoseConditionsFailDoesNotPlay() throws {
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, tracks: [0x200])],
            tracks: [
                Self.palette(0x200, [0x100, 0, 0x101], duration: 60, fadeOut: 5),
                Self.track(0x100, "a", fails: true), Self.track(0x101, "b")
            ]
        )
        setup.play(0x20)
        #expect(setup.names == ["music\\b.xwm"])
        setup.director.conditionsPass = { _ in true }
        setup.director.tick(deltaTime: 1)
        #expect(Set(setup.names) == ["music\\a.xwm", "music\\b.xwm"], "a silent layer tries again")
    }

    /// Six palettes deep; the innermost ends by its own clock and its layer starts again.
    @Test func aChildPaletteRunsByItsOwnClockAtAnyDepth() throws {
        let outer = (0 ..< 5).map { step in
            Self.palette(0x200 + step, [0x201 + step], duration: 60, fadeOut: 5)
        }
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, tracks: [0x200])],
            tracks: outer + [
                Self.palette(0x205, [0x100], duration: 10, fadeOut: 2), Self.track(0x100, "a")
            ]
        )
        setup.play(0x20)
        #expect(setup.names == ["music\\a.xwm"])
        let first = try #require(setup.engine.sources.first?.id)
        setup.director.tick(deltaTime: 8)
        #expect(setup.engine.isFading(id: first), "the child palette fades at its own time")
        setup.engine.advanceFades(deltaTime: 2.1)
        #expect(setup.names.isEmpty)
        setup.director.tick(deltaTime: 2)
        #expect(setup.names == ["music\\a.xwm"], "the outer palette picks the child again")
    }

    /// The outer stop reaches the children of a child palette with the outer `DNAM`. A
    /// child with cue points plays on.
    @Test func anOuterStopFadesTheChildrenOfAChildPalette() throws {
        var cued = Self.track(0x101, "cued")
        cued.cuePoints = [30]
        let setup = try Setup(
            types: [
                MusicFixture.TypeSpec(formID: 0x20, tracks: [0x200]),
                MusicFixture.TypeSpec(formID: 0x30, tracks: [0x102])
            ],
            tracks: [
                Self.palette(0x200, [0x201], duration: 60, fadeOut: 4),
                Self.palette(0x201, [0x100, 0, 0x101], duration: 30, fadeOut: 20),
                Self.track(0x100, "a"), cued, Self.track(0x102, "next")
            ]
        )
        setup.play(0x20)
        setup.play(0x30)
        setup.engine.advanceFades(deltaTime: 4.1)
        #expect(setup.names == ["music\\cued.xwm"])
        setup.director.tick(deltaTime: 60)
        setup.director.tick(deltaTime: 0.01)
        #expect(setup.names == ["music\\cued.xwm", "music\\next.xwm"])
    }

    @Test func aPaletteThatNamesItselfPlaysItsOtherChildren() throws {
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, tracks: [0x200])],
            tracks: [
                Self.palette(0x200, [0x200, 0x100], duration: 60, fadeOut: 5),
                Self.track(0x100, "a")
            ]
        )
        setup.play(0x20)
        #expect(setup.names == ["music\\a.xwm"])
    }

    /// The palette's clock counts the time it spends below a ducking type.
    @Test func aPaletteBelowADuckingTypeKeepsItsClock() throws {
        let setup = try Setup(
            types: [
                MusicFixture.TypeSpec(formID: 0x20, tracks: [0x200]),
                MusicFixture.TypeSpec(formID: 0x30, flags: 0x20, tracks: [0x102], priority: 1)
            ],
            tracks: [
                Self.palette(0x200, [0x100], duration: 60, fadeOut: 5),
                Self.track(0x100, "a"), Self.track(0x102, "over")
            ]
        )
        setup.play(0x20)
        let child = try #require(setup.engine.sources.first?.id)
        setup.director.addScriptedMusic(FormID(0x30))
        setup.director.tick(deltaTime: 56)
        #expect(!setup.engine.isFading(id: child), "it gets no updates while ducked")
        setup.director.removeScriptedMusic(FormID(0x30))
        setup.director.tick(deltaTime: 0.01)
        #expect(setup.engine.isFading(id: child), "FLTV - DNAM has passed")
    }

    /// `LNAM` with a begin past 0: the track goes back to that point, here once.
    @Test func aLoopJumpsToItsBegin() throws {
        var looped = Self.track(0x100, "a")
        looped.loop = 0.2 ... 0.4
        let setup = try Setup(
            types: [MusicFixture.TypeSpec(formID: 0x20, tracks: [0x100])], tracks: [looped]
        )
        setup.play(0x20)
        let first = try #require(setup.engine.sources.first?.id)
        try MusicDirectorFixture.render(setup.engine, seconds: 0.38)
        setup.director.tick(deltaTime: 0.38)
        let second = try #require(setup.engine.sources.first?.id)
        #expect(second != first)
        try MusicDirectorFixture.render(setup.engine, seconds: 0.19)
        let position = try #require(setup.engine.playbackPosition(ofSource: second))
        #expect(abs(position - 0.39) < 0.01)
        setup.director.tick(deltaTime: 0.19)
        #expect(setup.engine.sources.map(\.id) == [second], "after the last jump it plays on")
    }

    /// Without a finale the stop jumps to the last cue point.
    @Test func aCueStopWithoutAFinaleJumpsToTheLastCuePoint() throws {
        var cued = Self.track(0x100, "a")
        cued.cuePoints = [0.01, 40]
        let setup = try Setup(
            types: [
                MusicFixture.TypeSpec(formID: 0x20, tracks: [0x100]),
                MusicFixture.TypeSpec(formID: 0x30, tracks: [0x102])
            ],
            tracks: [cued, Self.track(0x102, "next")]
        )
        setup.play(0x20)
        setup.play(0x30)
        setup.director.tick(deltaTime: 0.01)
        try MusicDirectorFixture.render(setup.engine, seconds: 0.1)
        let id = try #require(setup.engine.sources.first?.id)
        #expect(setup.names == ["music\\a.xwm"])
        #expect(try #require(setup.engine.playbackPosition(ofSource: id)) > 40)
        setup.engine.stopSource(id: id)
        setup.director.tick(deltaTime: 0.01)
        #expect(setup.director.readout.stoppingTracks == 0)
        setup.director.tick(deltaTime: 0.01)
        #expect(setup.names == ["music\\next.xwm"])
    }
}
