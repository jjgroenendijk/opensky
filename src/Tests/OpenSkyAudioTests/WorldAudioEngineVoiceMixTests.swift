// The level of a playing voice: the category of the dialogue partner or of the others, and
// the highlight groups. See docs/skyrim/audio/sound-mix.md.

@testable import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import simd
import Testing

@MainActor
struct WorldAudioEngineVoiceMixTests {
    private static let partnerVolume: Float = 0.8
    private static let otherVolume: Float = 0.4

    private static func engine() throws -> WorldAudioEngine {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        let partner = SoundCategory(
            formID: FormID(1), editorID: "Dialogue", parent: nil,
            staticVolumeMultiplier: partnerVolume
        )
        let other = SoundCategory(
            formID: FormID(2), editorID: "OtherVoices", parent: nil,
            staticVolumeMultiplier: otherVolume
        )
        engine.soundMix = SoundCategoryMix(
            categories: [1: partner, 2: other],
            roles: [.dialogueVoice: partner.formID, .nonDialogueVoice: other.formID]
        )
        return engine
    }

    private static func play(
        _ engine: WorldAudioEngine, at position: SIMD3<Float>, isPartner: Bool = false
    ) throws -> ActiveAudioSource {
        let playback = try engine.playVoice(
            fuzData: FUZFixture.file(
                audio: XWMFixture.file(packetCount: 4, blockAlign: 1487, channelCount: 1)
            ),
            name: "line", worldPosition: position,
            standing: VoiceStanding(feet: position, isDialoguePartner: isPartner)
        )
        let source = try #require(engine.sources.first { $0.id == playback.sourceID })
        // Past the half second before its end, in which a voice stops being near.
        source.voiceSeconds = 10
        return source
    }

    /// The voice moves to the partner's category in one second, and sounds from both meanwhile.
    @Test func theDialoguePartnerFadesIntoItsOwnCategory() throws {
        let engine = try Self.engine()
        let source = try Self.play(engine, at: SIMD3(900, 0, 0))
        #expect(abs(engine.mixLevel(of: source).gain - Self.otherVolume) < 1e-4)
        engine.setStanding(
            VoiceStanding(feet: SIMD3(900, 0, 0), isDialoguePartner: true), ofSource: source.id
        )
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.5)
        let halfway = (Self.partnerVolume + Self.otherVolume) / 2
        #expect(abs(engine.mixLevel(of: source).gain - halfway) < 1e-4)
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.5)
        #expect(abs(engine.mixLevel(of: source).gain - Self.partnerVolume) < 1e-4)
    }

    /// A sound that plays when the movie starts fades first; one that starts later is held.
    @Test func aSoundThatStartsUnderAMoviePausesAtOnce() throws {
        let engine = try Self.engine()
        let old = try Self.play(engine, at: SIMD3(900, 0, 0))
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.01)
        engine.movieMutesAudio = true
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.01)
        let new = try Self.play(engine, at: SIMD3(900, 0, 0))
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.01)
        #expect(!old.mixPaused)
        #expect(new.mixPaused)
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.1)
        #expect(old.mixPaused)
        engine.movieMutesAudio = false
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.01)
        #expect(!old.mixPaused && !new.mixPaused)
    }

    @Test func aNewLineOfThePartnerStartsInItsCategory() throws {
        let engine = try Self.engine()
        let source = try Self.play(engine, at: SIMD3(900, 0, 0), isPartner: true)
        #expect(abs(engine.mixLevel(of: source).gain - Self.partnerVolume) < 1e-4)
    }

    @Test func aNearVoiceTurnsTheFarOneDownInItsCategory() throws {
        let engine = try Self.engine()
        let far = try Self.play(engine, at: SIMD3(900, 0, 0))
        let near = try Self.play(engine, at: SIMD3(100, 0, 0))
        engine.advanceSoundMix(SoundMixInputs(), seconds: 0.5)
        #expect(abs(engine.mixLevel(of: near).gain - Self.otherVolume) < 1e-4)
        let down = Self.otherVolume * VoiceMix.turnedDownGain
        #expect(abs(engine.mixLevel(of: far).gain - down) < 1e-4)
    }

    /// Near, in a paused menu, and as the dialogue partner: nothing but the master level counts.
    @Test func aVoiceWithNoCategoryKeepsItsLevelAndTurnsNothingDown() throws {
        let engine = try Self.engine()
        let far = try Self.play(engine, at: SIMD3(900, 0, 0))
        let playback = try engine.playVoice(
            fuzData: FUZFixture.file(
                audio: XWMFixture.file(packetCount: 4, blockAlign: 1487, channelCount: 1)
            ),
            name: "thing", worldPosition: SIMD3(100, 0, 0),
            standing: VoiceStanding(isDialoguePartner: true, hasNoCategory: true)
        )
        let thing = try #require(engine.sources.first { $0.id == playback.sourceID })
        thing.voiceSeconds = 10
        engine.advanceSoundMix(SoundMixInputs(menuMode: true, dialogue: true), seconds: 1)
        #expect(engine.mixLevel(of: thing) == SoundCategoryLevel(gain: 1, paused: false))
        #expect(abs(engine.mixLevel(of: far).gain - Self.otherVolume) < 1e-4)
    }
}
