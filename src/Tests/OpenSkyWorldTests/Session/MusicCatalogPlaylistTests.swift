// Music playlist assembly: MUSC flag handling, palette expansion, playable
// track filtering, deterministic ordering, the crossfade duration, and the
// selection equality the director uses as its restart guard. Split from
// MusicCatalogTests for the strict type-length limit; same synthetic fixtures.

@testable import OpenSkyAudio
@testable import OpenSkyFormatsESM
import OpenSkyWorldFixtures
import Testing

struct MusicCatalogPlaylistTests {
    // MARK: - Flags and ordering

    @Test func cycleTracksWithMaintainOrderKeepsTheAuthoredOrder() {
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x20),
            musicStore: MusicFixture.makeDefaultStore(),
            weatherStore: nil
        )
        #expect(selection.advance == .cycle)
        #expect(selection.tracks.map(\.editorID) == ["TrackA", "TrackB"])
    }

    @Test func playsOneSelectionKeepsEveryTrackToPickFrom() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(
                formID: 0x40, flags: 0x0001, tracks: [0x100, 0x101]
            )],
            tracks: [
                MusicFixture.TrackSpec(formID: 0x100, editorID: "One", file: "Music\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x101, editorID: "Two", file: "Music\\b.xwm")
            ]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.advance == .stopAfterOne)
        #expect(selection.tracks.count == 2)
    }

    @Test func noCycleFlagRepeatsASingleTrack() {
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x30),
            musicStore: MusicFixture.makeDefaultStore(),
            weatherStore: nil
        )
        #expect(selection.advance == .repeatCurrent)
    }

    /// The play order belongs to the type's memory, so two cells that carry the same
    /// playlist select the same music and the track plays on between them.
    @Test func tracksKeepTheirRecordOrderWhateverTheCell() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(
                formID: 0x40, flags: 0x0004, tracks: [0x100, 0x101, 0x102]
            )],
            tracks: (0 ..< 3).map { index in
                MusicFixture.TrackSpec(
                    formID: 0x100 + UInt32(index),
                    editorID: "T\(index)",
                    file: "Music\\t\(index).xwm"
                )
            }
        )
        func selection(cellIdentity: UInt32) -> MusicSelection {
            MusicSelection.resolve(
                context: MusicContext(
                    isInterior: false,
                    cellMusicType: FormID(0x40),
                    regions: [],
                    worldspaceMusicType: nil,
                    cellIdentity: cellIdentity
                ),
                musicStore: store,
                weatherStore: nil
            )
        }
        let first = selection(cellIdentity: 1)
        #expect(first.tracks.map(\.editorID) == ["T0", "T1", "T2"])
        #expect(first.cyclesTracks && !first.maintainsTrackOrder)
        #expect(first == selection(cellIdentity: 7))
    }

    // MARK: - Palettes and playability

    @Test func aPaletteKeepsItsChildrenAsALayer() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(
                formID: 0x40, flags: 0x000C, tracks: [0x100]
            )],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x100,
                    editorID: "Palette",
                    type: MusicFixture.paletteTag,
                    children: [0x101, 0x102]
                ),
                MusicFixture.TrackSpec(formID: 0x101, editorID: "Leaf1", file: "Music\\a.xwm"),
                MusicFixture.TrackSpec(formID: 0x102, editorID: "Leaf2", file: "Music\\b.xwm")
            ]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.tracks.map(\.editorID) == ["Palette"])
        #expect(selection.tracks.first?.palette?.layers
            == [[FormID(0x101), FormID(0x102)]])
    }

    /// A null `SNAM` entry starts the next layer; the game plays at most three.
    @Test func nullEntriesSplitAPaletteIntoLayers() {
        #expect(MusicPalette.layers([1, nil, 2, 3, nil, nil, 4]) == [[1], [2, 3], []])
        #expect(MusicPalette.layers([nil, 1]) == [[], [1]])
    }

    @Test func selfReferencingPaletteTerminates() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(formID: 0x40, flags: 0x000C, tracks: [0x100])],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x100,
                    editorID: "Loop",
                    type: MusicFixture.paletteTag,
                    children: [0x100, 0x101]
                ),
                MusicFixture.TrackSpec(formID: 0x101, editorID: "Leaf", file: "Music\\a.xwm")
            ]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.tracks.first?.palette?.layers == [[FormID(0x100), FormID(0x101)]])
    }

    /// A silent track with an `FLTV` becomes that many seconds of silence; one without a
    /// duration has nothing to play and is dropped.
    @Test func silentTrackBecomesTimedSilence() {
        let store = MusicFixture.makeStore(
            types: [
                MusicFixture.TypeSpec(formID: 0x40, flags: 0x000C, tracks: [0x100, 0x101, 0x102])
            ],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x100, editorID: "Silence", type: MusicFixture.silentTag, duration: 30
                ),
                MusicFixture.TrackSpec(formID: 0x101, editorID: "Audible", file: "Music\\a.xwm"),
                MusicFixture.TrackSpec(
                    formID: 0x102, editorID: "Empty", type: MusicFixture.silentTag
                )
            ]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.tracks.map(\.editorID) == ["Silence", "Audible"])
        #expect(selection.tracks.map(\.path) == [nil, "music\\a.xwm"])
        #expect(selection.tracks.first?.silenceSeconds == 30)
    }

    /// A palette lasts its `FLTV` seconds and fades its children over its `DNAM`.
    @Test func aPaletteCarriesItsDurationAndFade() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(formID: 0x40, flags: 0x000C, tracks: [0x100])],
            tracks: [
                MusicFixture.TrackSpec(
                    formID: 0x100, editorID: "Palette", type: MusicFixture.paletteTag,
                    children: [0x101], duration: 90, fadeOut: 4
                ),
                MusicFixture.TrackSpec(formID: 0x101, editorID: "Leaf", file: "Music\\a.xwm")
            ]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        let palette = selection.tracks.first?.palette
        #expect(palette?.durationSeconds == 90)
        #expect(palette?.fadeOutSeconds == 4)
    }

    /// A playlist whose every track is unplayable resolves to silence rather
    /// than to a selection the director could never start.
    @Test func playlistWithNoPlayableTrackIsSilent() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(formID: 0x40, tracks: [0x100])],
            tracks: [MusicFixture.TrackSpec(
                formID: 0x100, type: MusicFixture.silentTag
            )]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.isSilent)
        #expect(selection.musicType == FormID(0x40), "the winner is still reported")
    }

    // MARK: - Crossfade duration

    @Test func crossfadeComesFromTheMusicTypeFadeDuration() {
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x20),
            musicStore: MusicFixture.makeDefaultStore(),
            weatherStore: nil
        )
        #expect(selection.crossfadeSeconds == 4, "a WNAM of 3 s fades over at least 4 s")
    }

    @Test func crossfadeFallsBackToTheDefaultWhenUnauthored() {
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x30),
            musicStore: MusicFixture.makeDefaultStore(),
            weatherStore: nil
        )
        #expect(selection.crossfadeSeconds == MusicPlayRules.minimumStopFadeSeconds)
    }

    /// "Abrupt Transition" has no effect in the game.
    @Test func abruptTransitionStillFadesOverWNAM() {
        let store = MusicFixture.makeStore(
            types: [MusicFixture.TypeSpec(
                formID: 0x40, flags: 0x0002, fadeSeconds: 5, tracks: [0x100]
            )],
            tracks: [MusicFixture.TrackSpec(formID: 0x100, file: "Music\\a.xwm")]
        )
        let selection = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x40),
            musicStore: store,
            weatherStore: nil
        )
        #expect(selection.crossfadeSeconds == 5)
    }

    // MARK: - Equality (the director's restart guard)

    @Test func twoContextsSelectingTheSamePlaylistCompareEqual() {
        let store = MusicFixture.makeDefaultStore()
        let viaCell = MusicSelection.resolve(
            context: MusicFixture.context(cellMusicType: 0x20),
            musicStore: store,
            weatherStore: nil
        )
        let viaWorld = MusicSelection.resolve(
            context: MusicFixture.context(worldspaceMusicType: 0x20),
            musicStore: store,
            weatherStore: nil
        )
        #expect(viaCell == viaWorld)
    }
}
