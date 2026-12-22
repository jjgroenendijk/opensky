// How a script's line sounds, and whom an actor speaks to.

import Foundation
import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyPhysics
import OpenSkyQuestsInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct StoryScriptedSayTests {
    private typealias Speaker = StoryScriptedSayAdapter.Speaker
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private let social = FakeSocialEventPort()
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let partner = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let base = FormID(0x30)

    init() {
        adapter = StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeDialogue.speechTimersValue = SpeechTimerSettings()
        host.fakeDialogueWorld.headPositionResult = .zero
        host.fakeStoryManager.social = social
        social.stateValue = SocialState()
    }

    @Test func theLoadedBodyAndTheBaseTellTheSpeakersApart() throws {
        let say = adapter.frames.scriptedSay
        #expect(say.kind(of: .player) == .nearActor)
        #expect(say.kind(of: Self.speaker) == .thing)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.baseObjectResult = Self.base
        host.fakeScripts.bridge = bridge
        #expect(say.kind(of: Self.speaker) == .thing, "its base is no NPC")
        host.fakeMenuWorld.raceOfBaseResult = FormID(0x31)
        #expect(say.kind(of: Self.speaker) == .awayActor(base: Self.base))
        host.fakeStreamer.residents.residentActorEntryResult = try Self.entry(of: Self.speaker)
        #expect(say.kind(of: Self.speaker) == .nearActor)
    }

    /// A dead actor is silent, loaded or not. Only a near actor waits for its own mouth.
    @Test func theDeadAndTheTalkingSayNothingNew() {
        let say = adapter.frames.scriptedSay
        let away = Speaker.awayActor(base: Self.base)
        #expect(say.maySpeak(Self.speaker, kind: .nearActor))
        host.fakeAudio.isSpeakingResult = true
        #expect(!say.maySpeak(Self.speaker, kind: .nearActor))
        #expect(say.maySpeak(Self.speaker, kind: away) && say.maySpeak(Self.speaker, kind: .thing))
        host.fakeAudio.isSpeakingResult = false
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(!say.maySpeak(Self.speaker, kind: .nearActor))
        #expect(!say.maySpeak(Self.speaker, kind: away))
    }

    /// A `Say` in the middle of a line is lost, and the line plays on.
    @Test func aNearActorThatStillTalksDropsTheNewLine() {
        let say = adapter.frames.scriptedSay
        host.fakeAudio.isSpeakingResult = true
        #expect(!say.say(
            topic: FormID(0x92), speaker: .player, speakAs: nil, inPlayersHead: false
        ))
        #expect(host.fakeAudio.isSpeakingCalls == [.player])
        #expect(host.fakeAudio.stopSpeakingCalls.isEmpty)
    }

    /// The flag counts only for a thing and for an actor far away.
    @Test func onlyAThingAndAFarActorSpeakInThePlayersHead() throws {
        let info = try DialogueFixture.info(Data())
        let say = adapter.frames.scriptedSay
        func inHead(_ kind: Speaker, flag: Bool) -> [Bool] {
            host.fakeAudio.speakCalls = []
            say.deliver(info, by: Self.speaker, kind: kind, inPlayersHead: flag)
            return host.fakeAudio.speakCalls.map(\.options.isInPlayersHead)
        }
        #expect(inHead(.nearActor, flag: true) == [false])
        #expect(inHead(.thing, flag: false) == [false])
        #expect(inHead(.thing, flag: true) == [true])
        #expect(inHead(.awayActor(base: Self.base), flag: true) == [true])
        #expect(inHead(.awayActor(base: Self.base), flag: false).isEmpty, "no sound")
        #expect(host.fakeMenuWorld.voiceTypeCalls == [Self.base])
        #expect(host.fakeSubtitles.sayAroundCalls.count == 4, "each line that is heard")
    }

    /// The line itself also waits out `fSpeechDelay`; its text does not.
    @Test func theTextOfATalkingObjectStaysForTheSubtitleDelay() throws {
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.speaker, formID: FormID(0x20), isPersistent: true,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
                "REFR", formID: 0x20,
                data: ESMFixture.field("NAME", ESMFixture.u32(0x30))
                    + ESMFixture.field("DATA", Data(count: 24))
            ))))
        )
        let info = try DialogueFixture.info(Data())
        let lines = adapter.frames.scriptedSay.sceneLines
        #expect(lines.lineDuration(of: info, speaker: Self.speaker) == 8.1)
        #expect(lines.nonActorSeconds(of: info, speaker: Self.speaker) == 8)
    }

    /// The range of a scene line follows the output model of its own `INFO`.
    @Test func theRangeOfASceneLineIsAskedWithItsOwnModel() throws {
        let info = try DialogueFixture.info(
            DialogueFixture.infoData(flags: 0x2000)
                + ESMFixture.field("ONAM", ESMFixture.u32(0x42))
        )
        #expect(!adapter.isInVoiceRange(of: info, speaker: Self.speaker))
        host.fakeAudio.isInVoiceRangeResult = true
        #expect(adapter.isInVoiceRange(of: info, speaker: Self.speaker))
        let calls = host.fakeAudio.isInVoiceRangeCalls
        #expect(calls.map(\.speaker) == [Self.speaker, Self.speaker])
        #expect(calls.map(\.options.outputModel) == [FormID(0x42), FormID(0x42)])
    }

    /// A line at an actor sets the target, and it holds until the line is over.
    @Test func theTargetIsWhoTheLastLineWasSaidTo() throws {
        #expect(adapter.dialogueTarget(of: Self.speaker) == nil)
        line(at: Self.partner)
        #expect(adapter.dialogueTarget(of: Self.speaker) == nil, "the target is no actor")
        host.fakeStreamer.referenceEntryKeyResult = try Self.entry(of: Self.partner)
        line(at: Self.partner)
        line(at: nil)
        #expect(adapter.dialogueTarget(of: Self.speaker) == Self.partner)
        #expect(adapter.dialogueTarget(of: Self.partner) == nil)
        adapter.frames.runScenes(delta: 3)
        #expect(adapter.dialogueTarget(of: Self.speaker) == nil)
        #expect(adapter.state.addressed.isEmpty)
    }

    /// Between two lines of a scene the partner stays; a later scene starts with none.
    @Test func aSceneKeepsTheTargetBetweenItsLines() {
        line(at: .player)
        host.fakeScenes.sceneResult = FormID(0x80)
        adapter.frames.runScenes(delta: 3)
        #expect(adapter.dialogueTarget(of: Self.speaker) == .player)
        host.fakeScenes.sceneResult = nil
        adapter.frames.runScenes(delta: 0.1)
        host.fakeScenes.sceneResult = FormID(0x81)
        #expect(adapter.dialogueTarget(of: Self.speaker) == nil)
    }

    @Test func aRandomConversationGivesTheFirstSpeakerItsPartner() {
        var event = StoryEventData(event: "ADIA")
        event.actor1 = Self.speaker
        event.actor2 = Self.partner
        var state = SocialState()
        state.conversations = [SocialConversation(
            speaker: Self.speaker, partner: Self.partner, startedAt: 0
        )]
        social.stateValue = state
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        adapter.socialActs.run([.reportStoryEvent(event)])
        #expect(adapter.dialogueTarget(of: Self.speaker) == Self.partner)
        #expect(adapter.dialogueTarget(of: Self.partner) == nil)
        social.stateValue = SocialState()
        #expect(adapter.dialogueTarget(of: Self.speaker) == nil)
    }

    @Test func theSpeakerOfThePlayersConversationSpeaksToThePlayer() {
        host.fakeDialogue.conversationSpeaker = Self.speaker
        #expect(adapter.dialogueTarget(of: Self.speaker) == .player)
    }

    private func line(at target: ReferenceKey?) {
        adapter.sceneLines.startLine(
            info: FormID(0x91), speaker: Self.speaker, lookAt: target, seconds: 2
        )
    }

    private static func entry(of key: ReferenceKey) throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(0x30)
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: 0x21,
            data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        )))
        return RuntimeReferenceEntry(
            key: key, formID: FormID(0x21), isPersistent: true, record: .actor(actor)
        )
    }
}
