// The voice range test: a box of the voice model's distance on each axis around the
// listener, measured from the speaker's feet.

import Foundation
import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWeather
@testable import OpenSkyWorld
import Testing

@MainActor
private final class FakeSpeakerWorld: AudioWorld {
    var audioWorldData: (any AudioRecordsPort)?
    var audioFileSystem: (any GameFileSource)?
    var audioListenerPose: (position: SIMD3<Float>, yaw: Float) = (.zero, 0)
    var playerFootstepArmatures: [FormID]?
    var playerGait: LocomotionGait?
    var playerFeetPosition: SIMD3<Float>?
    var audioAnimationTime: Float = 0
    var head: SIMD3<Float>?
    var feet: SIMD3<Float>?
    var partner: ReferenceKey?
    var isThing = false

    func lipSyncTarget() -> LipSyncPlayback? {
        nil
    }

    func lipSyncTarget(for _: ReferenceKey) -> LipSyncPlayback? {
        nil
    }

    func lipVariableNames(of _: ReferenceKey) -> [String] {
        []
    }

    func setLipVariables(_: [String: Float], of _: ReferenceKey) {}

    func speakerHeadPosition(of _: ReferenceKey) -> SIMD3<Float>? {
        head
    }

    func isActorSpeaker(_: ReferenceKey) -> Bool {
        !isThing
    }

    func speakerFeetPosition(of _: ReferenceKey) -> SIMD3<Float>? {
        feet
    }

    func isConversationSpeaker(_ speaker: ReferenceKey) -> Bool {
        speaker == partner
    }

    func playerConditionsPass(_: [Condition]) -> Bool {
        true
    }

    func audioStarted(
        engine _: WorldAudioEngine,
        sounds _: WorldAudioSoundDirector,
        music _: WorldMusicDirector,
        footsteps _: WorldAudioFootstepDirector
    ) {}
}

private struct EffectRecordsOnly: AudioRecordsPort {
    var soundStore: SoundRecordStore?
    var footstepStore: FootstepStore?
    var musicStore: MusicRecordStore?
    var aspcStore: AcousticSpaceStore?
    var materialTypes: MaterialTypeIndex?
    var effectRecords: EffectRecordStore?
    var weatherSystem: WeatherSystem?
}

struct AudioVoiceRangeTests {
    private static let speaker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x14)

    @Test func aSpeakerInsideTheBoxIsInRangeEvenPastTheLimitDiagonally() {
        let corner = SIMD3<Float>(2900, 2900, 2900)
        #expect(AudioCoordinator.isInVoiceRange(corner, listener: .zero, limit: 3000))
    }

    @Test func aSpeakerAtOrPastTheLimitOnOneAxisIsTooFar() {
        let edge = SIMD3<Float>(0, -3000, 0)
        #expect(!AudioCoordinator.isInVoiceRange(edge, listener: .zero, limit: 3000))
        let past = SIMD3<Float>(100, 0, 3100)
        #expect(!AudioCoordinator.isInVoiceRange(past, listener: SIMD3(100, 0, 0), limit: 3000))
    }

    @Test func noLimitMeansAnyDistance() {
        #expect(AudioCoordinator.isInVoiceRange(SIMD3(1e6, 0, 0), listener: .zero, limit: nil))
    }

    /// The default object's model reaches 500 units, and the line's own model 900.
    @MainActor
    @Test func theFeetAreTestedAgainstTheVoiceModelsDistance() throws {
        let world = FakeSpeakerWorld()
        world.audioWorldData = try EffectRecordsOnly(effectRecords: Self.records())
        let audio = AudioCoordinator(world: world)
        world.head = SIMD3(0, 0, 600)
        world.feet = SIMD3(0, 0, 480)
        #expect(audio.isInVoiceRange(Self.speaker, options: .standard))
        world.feet = SIMD3(0, 0, 500)
        #expect(!audio.isInVoiceRange(Self.speaker, options: .standard))
        let own = SpokenLineOptions(outputModel: FormID(0x42))
        #expect(audio.isInVoiceRange(Self.speaker, options: own))
        #expect(audio.isInVoiceRange(.player, options: .standard), "the 2D model has no limit")
        #expect(!audio.isInVoiceRange(Self.speaker, options: .standard))
        world.partner = Self.speaker
        #expect(audio.isInVoiceRange(Self.speaker, options: .standard))
    }

    @MainActor
    @Test func aLineInThePlayersHeadUsesTheFlatModel() throws {
        let world = FakeSpeakerWorld()
        world.audioWorldData = try EffectRecordsOnly(effectRecords: Self.records())
        let audio = AudioCoordinator(world: world)
        let own = SpokenLineOptions(outputModel: FormID(0x42))
        #expect(audio.voiceModel(of: Self.speaker, options: own)?.routing == .positional)
        let inHead = audio.voiceModel(of: Self.speaker, options: own.inPlayersHead())
        #expect(inHead?.routing == .nonPositional)
        #expect(inHead?.attenuation == nil)
    }

    /// The feet count for an actor through any model, and never for a thing or a line in the
    /// player's head. The player's flat voice goes with the dialogue partner's.
    @MainActor
    @Test func anActorCountsByItsFeetAndAThingNever() throws {
        let world = FakeSpeakerWorld()
        world.audioWorldData = try EffectRecordsOnly(effectRecords: Self.records())
        world.feet = SIMD3(1, 2, 3)
        let audio = AudioCoordinator(world: world)
        let noCategory = VoiceStanding(hasNoCategory: true)
        let feet = VoiceStanding(feet: world.feet)
        #expect(audio.standing(of: Self.speaker, options: .standard) == feet)
        let inHead = SpokenLineOptions.standard.inPlayersHead()
        #expect(audio.standing(of: Self.speaker, options: inHead) == noCategory)
        #expect(audio.standing(of: .player, options: .standard).isDialoguePartner)
        let own = SpokenLineOptions(outputModel: FormID(0x42))
        #expect(audio.standing(of: Self.speaker, options: own) == feet)
        #expect(!audio.standing(of: .player, options: own).isDialoguePartner)
        world.partner = Self.speaker
        #expect(audio.standing(of: Self.speaker, options: .standard).isDialoguePartner)
        world.partner = nil
        world.isThing = true
        #expect(audio.standing(of: Self.speaker, options: .standard) == noCategory)
    }

    /// A speaker that is no actor has no head, so its voice comes from its place.
    @MainActor
    @Test func aThingSpeaksFromItsPlace() {
        let world = FakeSpeakerWorld()
        world.feet = SIMD3(1, 2, 3)
        let audio = AudioCoordinator(world: world)
        #expect(audio.voicePosition(of: Self.speaker, options: .standard) == SIMD3(1, 2, 3))
    }

    private static func records() throws -> EffectRecordStore {
        func model(_ id: UInt32, type: UInt32, reach: Float?) -> Data {
            var fields = ESMFixture.field("NAM1", ESMFixture.u8(reach == nil ? 0 : 1, 0, 0, 0))
                + ESMFixture.field("MNAM", ESMFixture.u32(type))
            if let reach {
                fields += ESMFixture.field(
                    "ANAM", ESMFixture.u32(0) + ESMFixture.f32(70, reach)
                        + ESMFixture.u8(100, 50, 20, 5, 0, 0, 0, 0)
                )
            }
            return ESMFixture.record("SOPM", formID: id, data: fields)
        }
        let objects = Data("DOP3".utf8) + ESMFixture.u32(0x40)
            + Data("DOP2".utf8) + ESMFixture.u32(0x41)
        let data = ESMFixture.tes4()
            + ESMFixture.topGroup("DOBJ", contents: ESMFixture.record(
                "DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", objects)
            ))
            + ESMFixture.topGroup(
                "SOPM",
                contents: model(0x40, type: 0, reach: 500)
                    + model(0x41, type: 1, reach: nil) + model(0x42, type: 0, reach: 900)
            )
        return try EffectRecordStore(plugins: [("Skyrim.esm", ESMFile(data: data))])
    }
}
