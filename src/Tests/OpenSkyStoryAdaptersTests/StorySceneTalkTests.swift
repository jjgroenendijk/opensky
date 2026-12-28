// The scene cast, scene lines, and ambient talk parts time, delay, and voice each line.

import Foundation
import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyPhysics
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct StorySceneTalkTests {
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let owner = ScenePackageOwner(scene: FormID(0x80), action: 1)

    init() {
        adapter = StoryWorldAdapter(
            game: host,
            stage: nil,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeDialogue.speechTimersValue = SpeechTimerSettings()
        host.fakeScenes.catalogValue = .empty
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
    }

    @Test func scenePackagesRunAsOverrides() {
        host.fakePackages.runOverrideResult = .done
        #expect(adapter
            .runScenePackages([FormID(0x90)], actor: Self.speaker, owner: Self.owner) == .done)
        host.fakePackages.runOverrideResult = .running
        #expect(adapter.runScenePackages([], actor: Self.speaker, owner: Self.owner) == .running)
        adapter.releaseScenePackages(actor: Self.speaker, owner: Self.owner)
        #expect(host.fakePackages.runOverrideCalls.map(\.override.packages) == [[FormID(0x90)], []])
        host.fakePackages.runOverrideResult = .notSimulated
        #expect(
            adapter.runScenePackages([], actor: Self.speaker, owner: Self.owner) == .notSimulated
        )
        #expect(host.fakePackages.clearOverrideCalls.map(\.actor) == [Self.speaker])
    }

    @Test func aReplacedOverrideIsAReplacedScenePackage() {
        host.fakePackages.isOverrideReplacedResult = true
        #expect(adapter.scenePackagesWereReplaced(actor: Self.speaker, owner: Self.owner))
        #expect(host.fakePackages.isOverrideReplacedCalls.map(\.owner)
            == [PackageOverrideOwner(source: FormID(0x80), slot: 1)])
    }

    @Test func aPlacedThingIsNoActor() throws {
        let entry = try Self.actorEntry()
        adapter.state.persistentReferences = RuntimeReferenceIndex(entries: [entry])
        #expect(!adapter.sceneActorStatus(Self.speaker).contains(.notAnActor))
        var fields = Data()
        fields.appendUInt32(0x30)
        let thing = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x20,
            data: ESMFixture.field("NAME", fields) + ESMFixture.field("DATA", Data(count: 24))
        )))
        adapter.state.persistentReferences = RuntimeReferenceIndex(entries: [
            RuntimeReferenceEntry(
                key: Self.speaker, formID: FormID(0x20), isPersistent: true,
                record: .reference(thing)
            )
        ])
        #expect(adapter.sceneActorStatus(Self.speaker).contains(.notAnActor))
    }

    @Test func theActorStatusReadsDeathAndConversation() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        host.fakeDialogue.conversationSpeaker = Self.speaker
        #expect(adapter.sceneActorStatus(Self.speaker) == [.dead, .inPlayerDialogue])
        #expect(adapter.sceneSeconds == 0)
        #expect(adapter.sceneFragments == nil)
        adapter.stopQuest(FormID(0x90))
    }

    @Test func aDisabledOrRaisedActorIsNoSpeaker() {
        host.fakeMagic.reanimatedActors = [Self.speaker]
        #expect(adapter.sceneActorStatus(Self.speaker).contains(.dead))
        host.fakeMagic.reanimatedActors = []
        #expect(adapter.sceneActorStatus(Self.speaker).isDisjoint(with: [.dead, .disabled]))
    }

    /// Scene time is the sum of the frame times, and a pausing menu holds the scenes.
    @Test func sceneTimeFollowsTheFrames() {
        adapter.frames.runScenes(delta: 0.125)
        adapter.frames.runScenes(delta: 0)
        adapter.frames.runScenes(delta: 0.125)
        #expect(adapter.sceneSeconds == 0.25)
        #expect(host.fakeScenes.tickCallCount == 2)
    }

    @Test func aLoadedFaceGetsAndLosesItsSceneEmotion() throws {
        let entry = try Self.actorEntry()
        host.fakeStreamer.referenceEntryKeyResult = entry
        host.fakeScenes.sceneEmotionsResult = [Self.speaker: SceneEmotion(type: 5, value: 60)]
        adapter.frames.runScenes(delta: 0.125)
        adapter.frames.runScenes(delta: 0.125)
        host.fakeScenes.sceneEmotionsResult = [:]
        adapter.frames.runScenes(delta: 0.125)
        let calls = host.fakeFaceMorphs.setSceneEmotionCalls
        #expect(calls.map(\.emotion) == [.happy, nil])
        #expect(calls.map(\.value) == [60, 0])
    }

    @Test func onlyThePlayerAndAResidentActorHaveALoadedBody() {
        #expect(adapter.hasLoadedBody(.player))
        #expect(!adapter.hasLoadedBody(Self.speaker))
    }

    @Test func anAbsentSpeakerHasAnInstantLine() throws {
        let info = try DialogueFixture.info(Data())
        #expect(adapter.lineDuration(of: info, speaker: Self.speaker) == 0)
        #expect(host.fakeStreamer.residents.residentActorEntryCalls == [Self.speaker])
        #expect(adapter.voicePaths(of: FormID(0x91), speaker: Self.speaker).isEmpty)
    }

    @Test func aLineStartsAtOnceAndOnlyItsVoiceWaitsOutTheSpeechDelay() {
        host.fakeDialogue.speechTimersValue?.speechDelay = 0.1
        host.fakeDialogueWorld.headPositionResult = .zero
        adapter.speak(info: FormID(0x91), speaker: Self.speaker, lookAt: .player, seconds: 2)
        #expect(host.fakeAudio.speakCalls.map(\.options.speechDelay) == [Double(Float(0.1))])
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.actor])
    }

    @Test func aLineWithoutDelayIsVoicedAndSubtitled() {
        host.fakeDialogue.speechTimersValue?.speechDelay = 0
        host.fakeDialogueWorld.headPositionResult = .zero
        adapter.sceneLines.run([
            .speak(SceneLine(
                speaker: Self.speaker,
                topic: FormID(0x92),
                info: FormID(0x91),
                lookAt: .player
            ))
        ])
        #expect(host.fakeAudio.speakCalls.map(\.paths) == [[]])
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.script])
        #expect(host.fakeSubtitles.sayAroundCalls.count == 1)
    }

    @Test func aSpeakerWithoutAHeadSaysNothing() {
        host.fakeDialogue.speechTimersValue?.speechDelay = 0
        adapter.speak(info: FormID(0x91), speaker: Self.speaker, lookAt: nil, seconds: 1)
        #expect(host.fakeDialogueWorld.headPositionCalls == [Self.speaker])
        #expect(host.fakeAudio.speakCalls.isEmpty)
    }

    @Test func withoutADialogueRuntimeNoLineIsChosen() {
        adapter.say(FormID(0x91), speaker: Self.speaker)
        #expect(adapter.sayTopic("TRES", speaker: Self.speaker, lookAt: .player) == nil)
        adapter.sayOwnLine(.knockOver, speaker: Self.speaker)
        adapter.notePlayerAct(.pushObject, on: nil)
        #expect(host.fakeDialogue.npcLineCalls.count == 1)
        #expect(host.fakeDialogue.notePlayerActCalls == [0])
        #expect(host.fakeAudio.speakCalls.isEmpty)
    }

    @Test func ambientSpeechWaitsForItsInterval() {
        for _ in 0 ..< StoryAmbientTalkAdapter.ambientSpeechInterval {
            adapter.ambientTalk.tickAmbientSpeech()
        }
        #expect(adapter.state.framesSinceAmbientSpeech == 0)
        #expect(adapter.state.lastAmbientSpeechSeconds == 0)
        #expect(host.fakeDialogue.ambientLinesCalls.isEmpty)
    }

    private static func actorEntry() throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(0x30)
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: 0x20,
            data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        )))
        return RuntimeReferenceEntry(
            key: speaker, formID: FormID(0x20), isPersistent: true, record: .actor(actor)
        )
    }
}
