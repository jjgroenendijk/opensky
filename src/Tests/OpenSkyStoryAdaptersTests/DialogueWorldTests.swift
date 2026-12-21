// The dialogue world starts talks, names speakers, and runs dialogue commands.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyPhysics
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
        #expect(host.fakeDialogueMenu.closeCallCount == (wasResident ? 1 : 0))
    }

    @Test(arguments: [false, true])
    func theMenuClosesWhenItsSpeakerDies(dead: Bool) {
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.speaker, feet: .zero, isDead: dead
        )
        adapter.closeMenuWhenConversationEnds(playerPlacements: 0)
        #expect(host.fakeDialogueMenu.closeCallCount == (dead ? 1 : 0))
    }

    @Test(arguments: [false, true])
    func theMenuClosesWhenThePlayerIsMoved(moved: Bool) {
        adapter.closeMenuWhenConversationEnds(playerPlacements: 3)
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        adapter.closeMenuWhenConversationEnds(playerPlacements: 3)
        adapter.closeMenuWhenConversationEnds(playerPlacements: moved ? 4 : 3)
        #expect(host.fakeDialogueMenu.closeCallCount == (moved ? 1 : 0))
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
            speakerInDialogue: Self.speaker, line: nil
        )
        host.fakeRuntimeState.conditionContextResult = base
        let dialogue = adapter.conditionContext()[resolution: DialogueResolution.self]
        #expect(dialogue.speakerInDialogue == Self.speaker)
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

    @Test func actorsWithoutAnEntryAreNoTalkCandidates() throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.speaker, feet: SIMD3(0, 50, 0))
        ]
        host.fakeFactions.hostilityResult = .neutral
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        #expect(adapter.speakers.talkCandidates(along: ray).isEmpty)
        #expect(host.fakeFactions.hostilityCalls == [Self.speaker])
    }

    /// Places the speaker 50 units ahead.
    private func placeSpeaker(isDead: Bool) throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.speaker, feet: SIMD3(0, 50, 0), isDead: isDead)
        ]
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x41, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.speaker, formID: FormID(0x41), isPersistent: true, record: .actor(actor)
        )
    }

    /// Furniture that disables activation takes its user off the crosshair; another seat
    /// only moves the actor off its controller.
    @Test func anActorInFurnitureThatDisablesActivationIsNoCandidate() throws {
        try placeSpeaker(isDead: false)
        host.fakeFactions.hostilityResult = .neutral
        let body = StaticCollisionShape(
            reference: FormID(0x41), transform: matrix_identity_float4x4,
            geometry: .sphere(radius: 8),
            bounds: ModelBounds(min: SIMD3(repeating: -8), max: SIMD3(repeating: 8))
        )
        host.fakeRagdollWorld.hitBodiesResult = [body]
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let standing = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(standing.hitBodies.count == 1)
        #expect(!standing.isOffItsController && !standing.isExtraLarge)
        var seat = FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        func sit() {
            host.fakeFurniture.occupancies = [Self.speaker: FurnitureOccupancy(
                seat: PackageSeat(furniture: .generated(3), index: 0, seat: seat), entry: 1
            )]
        }
        sit()
        #expect(adapter.speakers.talkCandidates(along: ray).first?.isOffItsController == true)
        seat.rules.disablesActivation = true
        sit()
        #expect(adapter.speakers.talkCandidates(along: ray).isEmpty)
    }

    /// A dead actor is searched instead: no hostility or talk check, and no pockets.
    @Test func aDeadActorIsASearchCandidate() throws {
        try placeSpeaker(isDead: true)
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let candidate = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(candidate.isDead && candidate.isOffItsController)
        #expect(!candidate.opensPockets)
        #expect(host.fakeFactions.hostilityCalls.isEmpty)
    }

    @Test func packageAndFacingCommandsReachTheirPorts() {
        adapter.run([
            .suspendPackage(Self.speaker), .resumePackage(Self.speaker), .stopActor(Self.speaker),
            .faceActor(Self.speaker, towards: .zero), .releaseFacing(Self.speaker),
            .spokeToPlayer(Self.speaker)
        ])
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
