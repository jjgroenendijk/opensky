// The game's priority list of music types: ducking, ties, no-queue, cue point
// finales, and palette layers (docs/skyrim/audio/music.md#the-games-music-list).
// Offline rendering only.

@testable import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import Testing

@MainActor
struct WorldMusicListTests {
    /// Explore (0x20), a ducking combat type like `MUSCombat` (0x40), and a scripted
    /// type (0x50) whose priority and flags a test sets.
    private static func store(
        scripted: MusicFixture.TypeSpec? = nil, combatTrack: MusicFixture.TrackSpec? = nil
    ) -> MusicRecordStore {
        var combat = MusicFixture.TypeSpec(
            formID: 0x40, editorID: "MUSCombat", flags: 0x24, fadeSeconds: 9, tracks: [0x103],
            priority: 2
        )
        combat.ducking = 10000
        return MusicFixture.makeStore(
            types: [
                MusicFixture.TypeSpec(
                    formID: 0x20, editorID: "MUSExplore", flags: 0x000C, tracks: [0x100]
                ),
                combat
            ] + [scripted].compactMap(\.self),
            tracks: [
                MusicFixture.TrackSpec(formID: 0x100, file: "Music\\explore\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x104, file: "Music\\special\\s.xwm"),
                combatTrack ?? MusicFixture.TrackSpec(formID: 0x103, file: "Music\\combat\\d.xwm")
            ]
        )
    }

    private func names(_ engine: WorldAudioEngine) -> [String] {
        MusicDirectorFixture.musicSourceIDs(engine)
            .compactMap { id in engine.sources.first { $0.id == id }?.name }
    }

    @Test func combatDucksTheTrackWhichFadesBackAfterwards() throws {
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(engine: engine, musicStore: Self.store())
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        let explore = try #require(MusicDirectorFixture.musicSourceIDs(engine).first)

        director.setCombatActive(true)
        engine.advanceFades(deltaTime: 1)
        #expect(names(engine) == ["music\\explore\\a.xwm", "music\\combat\\d.xwm"])
        #expect(try #require(engine.fadeGain(of: explore)) < 0.001)
        #expect(director.readout.duckedTypes == ["MUSExplore"])

        director.setCombatActive(false)
        director.tick(deltaTime: 1.0 / 60)
        engine.advanceFades(deltaTime: 9.1)
        director.tick(deltaTime: 1.0 / 60)
        #expect(names(engine) == ["music\\explore\\a.xwm"])
        #expect(engine.fadeGain(of: explore) == 1, "the same track came back")
    }

    @Test func aPriorityOneScriptPlaysOverCombat() throws {
        let scripted = MusicFixture.TypeSpec(
            formID: 0x50, editorID: "MUSSpecial", tracks: [0x104], priority: 1
        )
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(
            engine: engine, musicStore: Self.store(scripted: scripted)
        )
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        director.setCombatActive(true)
        director.addScriptedMusic(FormID(0x50))
        #expect(director.currentTrackName == "music\\special\\s.xwm")
        #expect(director.playingScriptedMusic == FormID(0x50))
    }

    @Test func onATieTheTypeOnTopKeepsPlaying() throws {
        let scripted = MusicFixture.TypeSpec(
            formID: 0x50, editorID: "MUSTie", tracks: [0x104], priority: 2
        )
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(
            engine: engine, musicStore: Self.store(scripted: scripted)
        )
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        director.setCombatActive(true)
        director.addScriptedMusic(FormID(0x50))
        #expect(director.currentStateName == "combat")
        #expect(director.scriptedMusic == [FormID(0x50)])
    }

    @Test func aNoQueueTypeIsDroppedUnlessItBeatsTheTop() throws {
        let scripted = MusicFixture.TypeSpec(
            formID: 0x50, editorID: "MUSWord", flags: 0x40, tracks: [0x104], priority: 5
        )
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(
            engine: engine, musicStore: Self.store(scripted: scripted)
        )
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        director.setCombatActive(true)
        director.addScriptedMusic(FormID(0x50))
        #expect(director.scriptedMusic.isEmpty, "priority 5 does not beat combat's 2")
        director.setCombatActive(false)
        director.addScriptedMusic(FormID(0x50))
        #expect(director.scriptedMusic == [FormID(0x50)], "it beats the no-music entry")
    }

    /// A stopped track with cue points waits for the next one, then fades out over
    /// 6 s while its finale fades in; the next music starts once the main file stops.
    @Test func aStoppedTrackEndsThroughItsFinale() throws {
        var track = MusicFixture.TrackSpec(formID: 0x103, file: "Music\\combat\\d.xwm")
        track.finale = "Music\\combat\\end.xwm"
        track.cuePoints = [0.01, 40]
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(
            engine: engine, musicStore: Self.store(combatTrack: track)
        )
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        director.setCombatActive(true)
        director.setCombatActive(false)
        #expect(director.readout.stoppingTracks == 1)
        director.tick(deltaTime: 1.0 / 60)
        #expect(names(engine).contains("music\\combat\\end.xwm"))
        #expect(names(engine).contains("music\\combat\\d.xwm"), "the main file still fades")
        engine.advanceFades(deltaTime: 6.1)
        director.tick(deltaTime: 1.0 / 60)
        #expect(director.readout.stoppingTracks == 0)
        #expect(!names(engine).contains("music\\combat\\d.xwm"))
    }

    /// A null `SNAM` entry starts a second layer; both layers sound at once.
    @Test func aLayeredPaletteSoundsEveryLayerAtOnce() throws {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(formID: 0x60, tracks: [0x200])],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x200, editorID: "Palette", type: MusicFixture.paletteTag,
                    children: [0x201, 0, 0x202], duration: 60, fadeOut: 5
                ),
                MusicFixture.TrackSpec(formID: 0x201, file: "Music\\layer\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x202, file: "Music\\layer\\b.xwm")
            ]
        )
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(engine: engine, musicStore: store)
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x60))
        #expect(Set(names(engine)) == ["music\\layer\\a.xwm", "music\\layer\\b.xwm"])
        #expect(director.readout.layerTracks.count == 2)
        director.tick(deltaTime: 1)
        #expect(director.readout.layerTracks.count == 2, "a live layer keeps playing")
        director.tick(deltaTime: 54)
        engine.advanceFades(deltaTime: 5.1)
        #expect(names(engine).isEmpty, "every layer faded at FLTV - DNAM")
    }

    /// A palette stopped by new music fades its layers over its own `DNAM`; the new type
    /// starts at `FLTV` and picks one of its two tracks at random.
    @Test func aStoppedPaletteFadesItsLayersAndTheNextTypeStarts() throws {
        let store = MusicFixture.makeStore(
            types: [
                MusicFixture.TypeSpec(formID: 0x60, tracks: [0x200]),
                MusicFixture.TypeSpec(formID: 0x20, tracks: [0x100, 0x101])
            ],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x200, editorID: "Palette", type: MusicFixture.paletteTag,
                    children: [0x201], duration: 60, fadeOut: 5
                ),
                MusicFixture.TrackSpec(formID: 0x201, file: "Music\\layer\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x100, file: "Music\\explore\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x101, file: "Music\\explore\\b.xwm")
            ]
        )
        let engine = try MusicDirectorFixture.makeRunningEngine()
        let director = MusicDirectorFixture.makeDirector(engine: engine, musicStore: store)
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x60))
        director.handleMusicContext(MusicFixture.context(cellMusicType: 0x20))
        director.tickWhilePaused(deltaTime: 1.0 / 60)
        engine.advanceFades(deltaTime: 5.1)
        director.tick(deltaTime: 1.0 / 60)
        #expect(names(engine).isEmpty, "the layer faded over DNAM; the next waits for FLTV")
        director.tick(deltaTime: 60)
        director.tick(deltaTime: 1.0 / 60)
        let playing = names(engine)
        #expect(playing.count == 1)
        #expect(playing.allSatisfy { $0.hasPrefix("music\\explore\\") })
    }
}
