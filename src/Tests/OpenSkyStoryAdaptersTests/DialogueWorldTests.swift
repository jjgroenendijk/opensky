// The dialogue world starts talks, names speakers, and runs dialogue commands.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyPlayer
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DialogueWorldTests {
    private let host = StoryHost()
    private let adapter: DialogueWorldAdapter
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        adapter = DialogueWorldAdapter(game: host, stage: nil)
    }

    @Test func aMountableSpeakerIsMountedNotGreeted() {
        host.fakeMountWorld.mountOnActivationResult = true
        adapter.handleTalkActivation(TalkActivationEvent(speaker: Self.speaker))
        #expect(host.fakeMountWorld.mountOnActivationCalls == [Self.speaker])
        #expect(host.fakeDialogueMenu.beginCalls.isEmpty)
    }

    @Test func aSneakingPlayerPicksPockets() {
        host.fakePlayer.isSneaking = true
        host.fakeContainerMenu.openPickpocketResult = true
        adapter.handleTalkActivation(TalkActivationEvent(speaker: Self.speaker))
        #expect(host.fakeContainerMenu.openPickpocketCalls == [Self.speaker])
        #expect(host.fakeDialogueMenu.beginCalls.isEmpty)
    }

    @Test func otherwiseTheTalkBegins() {
        adapter.handleTalkActivation(TalkActivationEvent(speaker: Self.speaker))
        #expect(host.fakeDialogueMenu.beginCalls == [Self.speaker])
    }

    /// A speaker that gets up from its seat is tried again with the player's distance.
    @Test func aHeldConversationIsTriedAgain() {
        adapter.retryHeldConversation(playerFeet: .zero)
        #expect(host.fakeDialogueMenu.retryHeldConversationCalls.isEmpty)
        host.fakeDialogueMenu.heldSpeaker = Self.speaker
        for dead in [false, true] {
            host.fakeActorWorld.combatActorResult = CombatActorObservation(
                key: Self.speaker, feet: SIMD3(0, 200, 0), isDead: dead
            )
            adapter.retryHeldConversation(playerFeet: .zero)
        }
        #expect(host.fakeDialogueMenu.retryHeldConversationCalls == [200, nil])
        let held = HeldConversation(speaker: Self.speaker, topic: nil)
        #expect(held.lasts(playerDistance: 300))
        #expect(!held.lasts(playerDistance: 301))
        #expect(!held.lasts(playerDistance: nil))
    }

    /// An unloaded or disabled speaker leaves the resident actors; a talking activator,
    /// never resident, keeps its menu.
    @Test(arguments: [false, true])
    func theMenuClosesWhenItsSpeakerLeavesTheResidentActors(wasResident: Bool) {
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        if wasResident {
            host.fakeActorWorld.combatActorResult = CombatActorObservation(
                key: Self.speaker, feet: .zero, isDead: false
            )
        }
        adapter.closeMenuWhenConversationEnds(playerPlacements: 0)
        host.fakeActorWorld.combatActorResult = nil
        adapter.closeMenuWhenConversationEnds(playerPlacements: 0)
        #expect(host.fakeDialogueMenu.closeCalls == (wasResident ? [.dismissed] : []))
    }

    @Test(arguments: [false, true])
    func theMenuClosesWhenItsSpeakerDies(dead: Bool) {
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.speaker, feet: .zero, isDead: dead
        )
        adapter.closeMenuWhenConversationEnds(playerPlacements: 0)
        #expect(host.fakeDialogueMenu.closeCalls == (dead ? [.dismissed] : []))
    }

    @Test(arguments: [false, true])
    func theMenuClosesWhenThePlayerIsMoved(moved: Bool) {
        adapter.closeMenuWhenConversationEnds(playerPlacements: 3)
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        adapter.closeMenuWhenConversationEnds(playerPlacements: 3)
        adapter.closeMenuWhenConversationEnds(playerPlacements: moved ? 4 : 3)
        #expect(host.fakeDialogueMenu.closeCalls == (moved ? [.leaving] : []))
    }

    @Test func theConditionContextCarriesSpeechCheckFactors() {
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        host.fakeDialogue.conversationSpeaker = Self.speaker
        host.fakePerks.multiplierResult = 2
        let context = adapter.conditionContext()
        #expect(context[resolution: SpeechCheckResolution.self].intimidationFactor == 2)
        #expect(context[resolution: SpeechCheckResolution.self].bribeFactor == 2)
        #expect(context[resolution: SpeechCheckResolution.self].playerGold == nil)
        #expect(host.fakePerks.multiplierCalls.map(\.target) == [Self.speaker, Self.speaker])
    }

    @Test func theConditionContextKeepsTheSpeakerAndAddsVoiceTypes() {
        var base = ConditionContext()
        base[resolution: DialogueResolution.self] = DialogueResolution(
            speakerInDialogue: Self.speaker
        )
        base[resolution: DialogueResolution.self].speech = [Self.speaker: ActorSpeechFacts()]
        host.fakeRuntimeState.conditionContextResult = base
        let dialogue = adapter.conditionContext()[resolution: DialogueResolution.self]
        #expect(dialogue.speakerInDialogue == Self.speaker)
        #expect(dialogue.speech.count == 1)
    }

    @Test func withoutScriptsOrStringsTheReadsAreEmpty() {
        #expect(adapter.questStates() == nil)
        _ = adapter.questAliases()
        #expect(adapter.fragments == nil)
        #expect(adapter.loadStrings() == nil)
        #expect(adapter.residentVoiceTypes().isEmpty)
    }

    /// A quest alias's display name replaces the speaker's own name.
    @Test func aDisplayNameNamesTheSpeaker() throws {
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x41, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.speaker, formID: FormID(0x41), isPersistent: true, record: .actor(actor)
        )
        host.fakeStreamer.residents.interactionNameResult = "Krev"
        host.fakeActorWorld.questDisplayNameResult = "Krev the Wise"
        #expect(adapter.speakerLabel(for: Self.speaker) == "Krev the Wise")
        #expect(host.fakeActorWorld.questDisplayNameCalls.map(\.baseName) == ["Krev"])
    }

    @Test func anUnknownSpeakerIsNamedByItsKey() {
        #expect(adapter.speakerLabel(for: Self.speaker) == Self.speaker.description)
        #expect(adapter.headPosition(of: Self.speaker) == nil)
        #expect(host.fakeStreamer.referenceEntryKeyCalls == [Self.speaker, Self.speaker])
    }

    @Test func packageAndFacingCommandsReachTheirPorts() {
        adapter.run([
            .suspendPackage(Self.speaker), .resumePackage(Self.speaker), .stopActor(Self.speaker),
            .faceActor(Self.speaker, towards: .zero), .releaseFacing(Self.speaker),
            .letStand(Self.speaker), .endStanding(Self.speaker), .spokeToPlayer(Self.speaker)
        ])
        #expect(host.fakePackages.standCalls == [Self.speaker])
        #expect(host.fakePackages.endStandingCalls == [Self.speaker])
        #expect(host.fakePackages.suspendCalls == [Self.speaker])
        #expect(host.fakePackages.resumeCalls == [Self.speaker])
        #expect(host.fakeStreamer.actors.stopActorCalls == [Self.speaker])
        #expect(host.fakeStreamer.actors.faceActorCalls.map(\.actor) == [Self.speaker])
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls == [Self.speaker])
    }

    /// The game sends no `BRIB` for a win and leaves the stat to the dialogue scripts
    /// (docs/skyrim/progression/statistics.md, How the game counts).
    @Test func aWonBribeCountsTheSkillButNoStat() {
        adapter.run([.speechChallengeWon(.bribe, speaker: Self.speaker)])
        #expect(host.fakeWorldState.incrementMiscStatCalls.isEmpty)
        #expect(host.fakeProgression.reportSpeechCheckWonCallCount == 1)
    }
}
