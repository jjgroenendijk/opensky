// The scene host parts that bring conversation partners together and say the
// detection lines.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct StoryConversationSceneTests {
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let partner = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let seat = FurnitureUse(
        sitState: .sitting, animationType: 1, entry: 0x10000, furniture: nil
    )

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

    @Test func partnersMeetThroughTheSocialPass() {
        let social = host.fakeStoryManager.social
        social.meetForSceneResult = true
        #expect(adapter.conversationPairs.meet(Self.speaker, Self.partner))
        #expect(social.meetForSceneCalls.map(\.first) == [Self.speaker])
        #expect(social.meetForSceneCalls.map(\.second) == [Self.partner])
        #expect(!adapter.conversationPairs.isWalkRefused(Self.speaker))
        social.isWalkRefusedResult = true
        #expect(adapter.conversationPairs.isWalkRefused(Self.speaker))
        adapter.conversationPairs.ended(Self.speaker, Self.partner)
        #expect(social.sceneEndedCalls.map(\.first) == [Self.speaker])
        #expect(social.sceneEndedCalls.map(\.second) == [Self.partner])
    }

    /// Every actor of the fake stands at one height.
    @Test func aPairAtOneHeightIsLevel() {
        host.fakeAiWorld.packageActorPositionResult = SIMD3(0, 0, 500)
        #expect(adapter.conversationPairs.areLevel(Self.speaker, Self.partner))
    }

    @Test func aFallenOrTalkingActorIsNotFreeForAScene() {
        #expect(adapter.sceneActorStatus(Self.speaker)
            .isDisjoint(with: [.helpless, .countsDown, .asleep]))
        let knockdowns = FakeKnockdownTrackerPort()
        knockdowns.isKnockedDownResult = true
        host.fakeRagdoll.knockdowns = knockdowns
        host.fakeDialogue.dialogueModeValue?.lineStarted(by: Self.speaker, time: 5)
        let status = adapter.sceneActorStatus(Self.speaker)
        #expect(status.contains(.helpless))
        #expect(status.contains(.countsDown))
    }

    /// A line between NPCs does not wait for the speaker to face the player.
    @Test func aSpeakerThatDoesNotTalkWithThePlayerCountsAsFacing() {
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
        #expect(host.fakeStreamer.actors.turnActorCalls.isEmpty)
    }

    /// Every head is at one place here, so no actor is far; without heads none is.
    @Test func aSpeakerNearThePlayerIsNotFar() {
        #expect(!adapter.sceneActorStatus(Self.speaker).contains(.farFromPlayer))
        host.fakeDialogueWorld.headPositionResult = .zero
        #expect(!adapter.sceneActorStatus(Self.speaker).contains(.farFromPlayer))
        #expect(!adapter.sceneActorStatus(.player).contains(.farFromPlayer))
    }

    /// Flag 0x02 or a sandbox that allows conversation lets the actor talk.
    @Test func aPackageWithoutTheConversationFlagForbidsTheTalk() {
        #expect(StorySceneCastAdapter.forbidsTalk(flags: 0x04, sandboxAllows: false))
        #expect(!StorySceneCastAdapter.forbidsTalk(flags: 0x06, sandboxAllows: false))
        #expect(!StorySceneCastAdapter.forbidsTalk(flags: 0x04, sandboxAllows: true))
        #expect(!StorySceneCastAdapter.forbidsTalk(flags: nil, sandboxAllows: false))
        #expect(!adapter.sceneActorStatus(Self.speaker).contains(.talkForbidden))
    }

    @Test func anActorThatSitsDownOrStandsUpIsChangingSeat() {
        #expect(!adapter.sceneActorStatus(Self.speaker).contains(.changingSeat))
        for (state, changes) in [
            (FurnitureUse.SitState.readyToSit, true), (.sitting, false), (.readyToStand, true)
        ] {
            var use = Self.seat
            use.sitState = state
            host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(
                uses: [Self.speaker: use], isAvailable: true
            )
            #expect(adapter.sceneActorStatus(Self.speaker).contains(.changingSeat) == changes)
        }
    }

    /// With a session the ambient pass builds its frame and asks for detection lines.
    @Test func theAmbientPassReachesTheDetectionLines() {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        host.gameSession = session
        for _ in 0 ..< StoryAmbientTalkAdapter.ambientSpeechInterval {
            adapter.ambientTalk.tickAmbientSpeech()
        }
        #expect(host.fakeDialogue.ambientLinesCalls.count == 1)
        #expect(host.fakeDialogue.detectionLinesCalls.isEmpty, "no combat loop runs")
    }

    @Test func theSavedDeadAreTheActorsTheStoreMarksDead() {
        let store = WorldStateStore()
        store.set(ActorDeathState(isDead: true), for: Self.speaker)
        store.set(ActorDeathState(isDead: false), for: Self.partner)
        #expect(StoryWorldAdapter.savedDead(in: store) == [Self.speaker])
    }

    /// A base counts as dead while its dead count is not 0, so also at -1.
    @Test func theDeadBasesAreTheOnesWithACountOtherThanZero() {
        let store = WorldStateStore()
        let change = ScriptedStateName.deadCountChange
        let base = { (id: UInt32) in ReferenceKey.plugin(name: "test.esm", objectID: id) }
        let bases: [ReferenceKey: ReferenceKey] = [
            .generated(1): base(0x50), .generated(2): base(0x51), .generated(3): base(0x52)
        ]
        store.set(ActorDeathState(isDead: true), for: .generated(1))
        store.set(ScriptedReferenceState(values: [change: -1]), for: .generated(2))
        store.set(ActorDeathState(isDead: true), for: .generated(3))
        store.set(ScriptedReferenceState(values: [change: -1]), for: .generated(3))
        store.set(ActorDeathState(isDead: true), for: .generated(4))
        store.set(ActorDeathState(isDead: true), for: .generated(5))
        store.set(PlacedTemporaryBase(base: .generated(9)), for: .generated(5))
        let dead = StoryWorldAdapter.SceneAndDeathReads.deadBases(in: store) { bases[$0] }
        #expect(dead == [base(0x50), base(0x51), .generated(9)])
    }

    /// Every search of one session asks, so the lists are kept until one of them can change.
    @Test func theSavedDeathsFollowTheStore() {
        let store = WorldStateStore()
        let base = ReferenceKey.plugin(name: "test.esm", objectID: 0x50)
        let deaths = SavedDeaths(bases: [Self.speaker: base])
        var search = QuestReferenceSearch(
            references: .empty, origin: nil, context: ConditionContext(), dead: []
        ) { _ in false }
        deaths.apply(to: &search, in: store)
        #expect(search.savedDead.isEmpty && search.deadBases.isEmpty)
        store.set(ActorDeathState(isDead: true), for: Self.speaker)
        deaths.apply(to: &search, in: store)
        #expect(search.savedDead == [Self.speaker])
        #expect(search.deadBases == [base])
        store.set(ActorDeathState(isDead: false), for: Self.speaker)
        deaths.apply(to: &search, in: store)
        #expect(search.savedDead.isEmpty && search.deadBases.isEmpty)
    }

    /// An actor whose race is not known is no large creature.
    @Test func anActorWithoutARaceIsNoLargeCreature() {
        #expect(!adapter.sceneCast.isLargeCreature(Self.speaker))
        #expect(host.fakeEffectsWorld.raceCalls == [Self.speaker])
    }

    @Test func theAliasSearchKnowsADestroyedObject() {
        let store = WorldStateStore()
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.destroyed, true)
        store.set(state, for: Self.speaker)
        #expect(StoryWorldAdapter.isDestroyed(Self.speaker, in: store))
        #expect(!StoryWorldAdapter.isDestroyed(Self.partner, in: store))
    }

    /// The record of the group names what its member says of the target.
    @Test func aFighterSpeaksByTheRecordOfItsGroup() throws {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        host.gameSession = session
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.speaker, feet: .zero)
        ]
        let loop = FakeCombatLoopRuntimePort()
        loop.perceptionGroups = [
            PerceptionGroup(id: 4, members: [Self.speaker], targets: [.player])
        ]
        loop.combatTargetResult = .player
        host.fakeCombat.loop = loop
        let perception = FakePerceptionRuntimePort()
        perception.stateResult = DetectionPairState()
        host.fakePerception.runtime = perception
        var lost = CombatTargetRecord()
        lost.phase = .lost
        let records: [(CombatTargetRecord, DetectionRecord)] = [
            (.noticed(at: .zero), .combat), (lost, .lost), (CombatTargetRecord(), .alert)
        ]
        for (record, expected) in records {
            perception.combatRecordResult = record
            for _ in 0 ..< StoryAmbientTalkAdapter.ambientSpeechInterval {
                adapter.ambientTalk.tickAmbientSpeech()
            }
            let member = try #require(host.fakeDialogue.detectionLinesCalls.last?.members.first)
            #expect(member.group == 4)
            #expect(member.record == expected)
        }
    }
}
