// The sound category mix over a synthetic SNCT tree shaped like the vanilla one.
// See docs/skyrim/audio/sound-mix.md.

import AVFoundation
@testable import OpenSkyAudio
import OpenSkyFormatsESM
import Testing

struct SoundCategoryMixTests {
    private static let master = FormID(0x1)
    private static let pausedFade = FormID(0x2)
    private static let pausedNow = FormID(0x3)
    private static let dialogueFade = FormID(0x4)
    private static let music = FormID(0x5)
    private static let submerged = FormID(0x6)
    private static let voice = FormID(0x7)

    private static func mix() -> SoundCategoryMix {
        let nodes = [
            SoundCategory(
                formID: master,
                editorID: "Master",
                parent: nil,
                staticVolumeMultiplier: 0.9
            ),
            SoundCategory(formID: dialogueFade, editorID: "SFXFade", parent: master),
            SoundCategory(formID: pausedFade, editorID: "PausedFade", parent: dialogueFade),
            SoundCategory(formID: pausedNow, editorID: "PausedNow", parent: master),
            SoundCategory(formID: voice, editorID: "Voice", parent: pausedNow),
            SoundCategory(
                formID: music,
                editorID: "Music",
                parent: master,
                staticVolumeMultiplier: 0.7
            ),
            SoundCategory(
                formID: submerged, editorID: "Submerged", flags: .muteWhenSubmerged,
                parent: pausedFade
            )
        ]
        return SoundCategoryMix(
            categories: Dictionary(uniqueKeysWithValues: nodes.map { ($0.formID.rawValue, $0) }),
            roles: [
                .pausedDuringMenuFade: pausedFade, .pausedDuringMenuImmediate: pausedNow,
                .fadesInDialogue: dialogueFade, .music: music
            ]
        )
    }

    @Test func staticVolumesMultiplyDownTheChain() {
        let level = Self.mix().level(of: Self.music)
        #expect(abs(level.gain - 0.63) < 0.0001)
        #expect(!level.paused)
        #expect(Self.mix().level(of: nil).gain == 1)
    }

    /// A menu value multiplies into its category and every category below it.
    @Test func aMenuValueLowersItsCategoryAndItsChildren() {
        var mix = Self.mix()
        mix.setMenuValues(["music": 0.5, "PAUSEDFADE": 0.5, "NoSuchCategory": 0.1])
        #expect(abs(mix.level(of: Self.music).gain - 0.315) < 0.0001)
        #expect(abs(mix.level(of: Self.submerged).gain - 0.45) < 0.0001)
        #expect(abs(mix.level(of: Self.voice).gain - 0.9) < 0.0001)
        #expect(mix.menuValues.count == 2)
    }

    /// A menu value set before the mix is installed still applies once it is.
    @MainActor
    @Test func theEngineKeepsMenuValuesForAMixInstalledLater() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let engine = WorldAudioEngine(manualRenderingFormat: format)
        engine.setMenuValue(0.5, categoryKey: "music")
        engine.soundMix = Self.mix()
        let gain = try #require(engine.soundMix?.level(of: Self.music).gain)
        #expect(abs(gain - 0.315) < 0.0001)
        engine.setMenuValue(.nan, categoryKey: "music")
        #expect(abs((engine.soundMix?.level(of: Self.music).gain ?? 0) - 0.63) < 0.0001)
    }

    /// Slow time changes the pitch of one category and what lies below it, in steps of more
    /// than 0.05.
    @Test func slowTimePitchesOnlyTheTimeSensitiveCategory() {
        let base = Self.mix()
        var mix = SoundCategoryMix(
            categories: base.categories, roles: [.timeSensitive: Self.dialogueFade]
        )
        var inputs = SoundMixInputs()
        inputs.timeScale = 0.96
        mix.advance(inputs, seconds: 0)
        #expect(mix.pitchMultiplier(of: Self.dialogueFade) == 1)
        inputs.timeScale = 0.3
        mix.advance(inputs, seconds: 0)
        #expect(mix.pitchMultiplier(of: Self.submerged) == 0.3)
        #expect(mix.pitchMultiplier(of: Self.music) == 1)
        #expect(mix.pitchMultiplier(of: nil) == 1)
    }

    @Test func aMenuFadesThenPausesTheFadeCategory() {
        var mix = Self.mix()
        mix.advance(SoundMixInputs(menuMode: true), seconds: 1.5)
        #expect(abs(mix.level(of: Self.pausedFade).gain - 0.45) < 0.0001)
        #expect(!mix.level(of: Self.pausedFade).paused)
        #expect(mix.level(of: Self.voice).paused)
        mix.advance(SoundMixInputs(menuMode: true), seconds: 2)
        #expect(mix.level(of: Self.pausedFade).paused)
        mix.advance(SoundMixInputs(), seconds: 0.5)
        #expect(mix.menuLevel == 0.5)
        #expect(!mix.level(of: Self.voice).paused)
    }

    @Test func dialogueDucksMusicAndTheFadeCategory() {
        var mix = Self.mix()
        mix.advance(SoundMixInputs(dialogue: true), seconds: 60)
        #expect(mix.musicLevel == SoundCategoryMix.musicDuckLevel)
        #expect(mix.dialogueLevel == SoundCategoryMix.dialogueDuckLevel)
        #expect(
            abs(mix.level(of: Self.pausedFade).gain - 0.9 * SoundCategoryMix.dialogueDuckLevel) <
                0.0001
        )
        #expect(mix.level(of: Self.voice).gain == 0.9)
        mix.advance(SoundMixInputs(), seconds: 4)
        #expect(mix.musicLevel > SoundCategoryMix.musicDuckLevel)
        #expect(mix.musicLevel < 1)
    }

    /// 40 dB in 100 ms, straight in decibels, and then the pause; the way back is the same.
    @Test func aMovieFadesTheMasterCategoryAndThenPausesIt() {
        var mix = Self.mix()
        let movie = SoundMixInputs(movieMute: true)
        mix.advance(movie, seconds: 0.05)
        let halfway = mix.level(of: Self.music)
        #expect(!halfway.paused)
        #expect(halfway.isUnderMovie)
        #expect(abs(halfway.gain - 0.63 * 0.1) < 0.0001)
        mix.advance(movie, seconds: 0.1)
        let held = mix.level(of: Self.music)
        #expect(held.paused)
        #expect(abs(held.gain - 0.63 * 0.01) < 0.0001)
        let free = mix.level(of: nil)
        #expect(!free.paused && !free.isUnderMovie, "a sound with no category plays on")
        mix.advance(SoundMixInputs(), seconds: 0.05)
        let back = mix.level(of: Self.music)
        #expect(!back.paused)
        #expect(abs(back.gain - 0.63 * 0.1) < 0.0001)
        mix.advance(SoundMixInputs(), seconds: 0.1)
        #expect(abs(mix.level(of: Self.music).gain - 0.63) < 0.0001)
    }

    @Test func underWaterMutesTheFlaggedCategory() {
        var mix = Self.mix()
        mix.advance(SoundMixInputs(submerged: true), seconds: 0)
        #expect(mix.level(of: Self.submerged).gain == 0)
        #expect(mix.level(of: Self.pausedFade).gain > 0)
    }

    @Test func theINISecondsSetTheRamps() {
        var mix = Self.mix()
        mix.timings.menuFadeOutSeconds = 0
        mix.advance(SoundMixInputs(menuMode: true), seconds: 0.01)
        #expect(mix.menuLevel == 0)
    }
}
