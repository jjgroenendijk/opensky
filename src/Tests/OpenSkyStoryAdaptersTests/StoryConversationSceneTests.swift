// The scene host parts that bring conversation partners together and say the
// detection lines.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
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
        #expect(adapter.conversationPartnersMeet(Self.speaker, Self.partner))
        #expect(social.meetForSceneCalls.map(\.partner) == [Self.partner])
    }

    /// A speaker whose AI is off cannot walk, so the partner comes to it.
    @Test func thePartnerWalksToASpeakerWithoutAI() {
        let social = host.fakeStoryManager.social
        host.fakeAiWorld.isAIDisabledResult = true
        #expect(!adapter.conversationPartnersMeet(Self.speaker, Self.partner))
        #expect(social.meetForSceneCalls.map(\.speaker) == [Self.partner])
        #expect(social.meetForSceneCalls.map(\.partner) == [Self.speaker])
        #expect(host.fakeAiWorld.isAIDisabledCalls == [Self.speaker])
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
        let dead = StoryWorldAdapter.SceneAndDeathReads.deadBases(in: store) { bases[$0] }
        #expect(dead == [base(0x50), base(0x51)])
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
}
