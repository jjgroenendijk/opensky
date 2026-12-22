// The scene host parts that bring conversation partners together and say the
// detection lines.

import Foundation
import OpenSkyActorPresentation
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
import simd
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

    /// The player is never turned, and a speaker without a head has nothing to face.
    @Test func aSpeakerWithoutAHeadCountsAsFacing() {
        #expect(adapter.sceneSpeakerFaces(.player, Self.partner, isPartner: true))
        #expect(adapter.sceneSpeakerFaces(Self.speaker, Self.partner, isPartner: true))
        #expect(adapter.currentPackage(of: Self.speaker) == nil)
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

    /// Every head is at one place in the fake, so the line to the listener points along +Y,
    /// and the speaker's own heading makes the angle.
    private func setSpeaker(facing degrees: Float) {
        host.fakeDialogueWorld.headPositionResult = .zero
        host.poses[Self.speaker] = [HeadTrackingCore.headBone: matrix_identity_float4x4]
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            placement: PlacedReference.Placement(
                position: .zero, rotation: SIMD3(0, 0, degrees * .pi / 180)
            ),
            scale: 1
        )
    }

    private func faces(isPartner: Bool = true) -> Bool {
        adapter.sceneSpeakerFaces(Self.speaker, Self.partner, isPartner: isPartner)
    }

    /// The line waits while the head is off by more than 20 degrees and the graph reports the
    /// target out of its reach; the body turns meanwhile.
    @Test func aSpeakerWhoseNeckCannotReachTurnsItsBody() throws {
        setSpeaker(facing: 90)
        host.fakeStreamer.actors.turnActorResult = 1
        #expect(faces(), "a target the neck reaches never waits")
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        #expect(!faces())
        let turn = try #require(host.fakeStreamer.actors.turnActorCalls.first)
        #expect(turn.heading == 0)
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls.isEmpty)
        setSpeaker(facing: 15)
        #expect(faces())
        adapter.frames.runScenes(delta: 0.125)
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls == [Self.speaker])
        adapter.frames.runScenes(delta: 0.125)
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls.count == 1, "released once")
    }

    /// A scene stopped during the turn asks nothing more, so the next frame lets go. A frame
    /// that a menu pauses keeps the turn.
    @Test func aStoppedSceneLetsGoOfItsTurningSpeaker() {
        setSpeaker(facing: 90)
        host.fakeStreamer.actors.turnActorResult = 1
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        #expect(!faces())
        adapter.frames.runScenes(delta: 0)
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls.isEmpty)
        adapter.frames.runScenes(delta: 0.125)
        #expect(host.fakeStreamer.actors.releaseActorFacingCalls == [Self.speaker])
    }

    /// The head's own turn counts, and a walking speaker may be off by 80 degrees.
    @Test func theTestIsOnTheHeadAndLooserForAWalker() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        host.fakeStreamer.actors.turnActorResult = 1
        setSpeaker(facing: 70)
        #expect(!faces())
        host.fakeHeadTracking.headTurnResult = 1.1
        #expect(faces(), "the head has turned 63 degrees left to the listener")
        host.fakeHeadTracking.headTurnResult = 0
        host.fakeStreamer.actors.isActorWalkingResult = true
        #expect(faces())
        setSpeaker(facing: 100)
        #expect(!faces())
    }

    /// Past 120 degrees only the speaker's own conversation partner is waited for.
    @Test func aTargetBehindIsWaitedForOnlyWhenItIsThePartner() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        host.fakeStreamer.actors.turnActorResult = 1
        setSpeaker(facing: 150)
        #expect(!faces(isPartner: true))
        #expect(faces(isPartner: false))
    }

    /// A listener past the head tracking distance is not waited for.
    @Test func aListenerOutOfTrackingReachIsNotWaitedFor() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        host.fakeStreamer.actors.turnActorResult = 1
        setSpeaker(facing: 90)
        host.fakeStoryManager.social.headTrackReachResult = 400
        #expect(!faces())
        host.fakeStoryManager.social.headTrackReachResult = -1
        #expect(faces())
    }

    /// Two riders of one mount talk without a turn. Two riders of a cart do not count.
    @Test func ridersOfOneMountDoNotWait() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        host.fakeStreamer.actors.turnActorResult = 1
        setSpeaker(facing: 90)
        let core = FakeVehicleCorePort()
        let vehicles = FakeVehiclePort()
        vehicles.core = core
        host.fakeVehicleWorld.vehicles = vehicles
        func ride(_ seat: VehicleSeat) {
            let link = VehicleLink(carrier: .generated(9), seat: seat)
            core.links = [Self.speaker: link, Self.partner: link]
        }
        ride(.fixed(matrix_identity_float4x4))
        #expect(!faces())
        ride(.bone("SaddleBone"))
        #expect(faces())
    }

    /// A speaker that OpenSky cannot turn does not hold its line for ever.
    @Test func aSpeakerThatCannotTurnStartsAtOnce() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        setSpeaker(facing: 90)
        #expect(faces(), "the streamer holds no body to turn")
        host.fakeStreamer.actors.turnActorResult = 1
        #expect(!faces())
        host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(
            uses: [Self.speaker: Self.seat], isAvailable: true
        )
        #expect(!faces(), "one seated speaker follows the normal rule")
        host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(
            uses: [Self.speaker: Self.seat, Self.partner: Self.seat], isAvailable: true
        )
        #expect(faces(), "two seated NPCs talk without a turn")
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
        let bases: [ReferenceKey: FormID] = [
            .generated(1): FormID(0x50), .generated(2): FormID(0x51), .generated(3): FormID(0x52)
        ]
        store.set(ActorDeathState(isDead: true), for: .generated(1))
        store.set(ScriptedReferenceState(values: [change: -1]), for: .generated(2))
        store.set(ActorDeathState(isDead: true), for: .generated(3))
        store.set(ScriptedReferenceState(values: [change: -1]), for: .generated(3))
        store.set(ActorDeathState(isDead: true), for: .generated(4))
        let dead = StoryWorldAdapter.SceneAndDeathReads.deadBases(in: store) { bases[$0] }
        #expect(dead == [FormID(0x50), FormID(0x51)])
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
