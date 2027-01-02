// The story world fires story events, drives scenes, and fills the story natives.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct StoryWorldTests {
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let killer = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let scene = FormID(0x80)

    init() {
        adapter = StoryWorldAdapter(
            game: host,
            stage: nil,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
    }

    @Test func aTopicIsNotSaidWithoutDialogueData() {
        for speakAs in [nil, Self.killer] {
            #expect(!adapter.sayTopicLine(
                topic: FormID(0x70), speaker: Self.actor, speakAs: speakAs, inPlayersHead: false
            ))
        }
    }

    @Test func withoutQuestsTheOpeningQuestCannotStart() {
        #expect(!adapter.startOpeningQuest())
        #expect(host.fakeHud.showNotificationCalls.count == 1)
        #expect(throws: (any Error).self) { try adapter.startQuest(FormID(0x90), event: nil) }
        #expect(throws: (any Error).self) {
            try adapter.continueQuestStart(FormID(0x90), event: StoryEventData(event: "SCPT")) {
                true
            }
        }
        adapter.questFailed(FormID(0x90))
        #expect(host.fakeHud.showNotificationCalls.count == 1)
    }

    @Test func withoutQuestsTheOpeningCannotBeSkipped() {
        #expect(!adapter.skipOpeningQuest(side: .hadvar))
        #expect(host.fakeHud.showNotificationCalls == ["New game: the opening quests are missing"])
        #expect(OpeningSkip.Side.hadvar.quest != OpeningSkip.Side.ralof.quest)
        #expect(OpeningSkip.openingStages.last == 1000)
    }

    @Test func theSocialTickRunsOncePerFrame() {
        let social = FakeSocialEventPort()
        host.fakeStoryManager.social = social
        adapter.socialActs.tick()
        #expect(social.tickCallCount == 1)
        #expect(host.fakeStoryManager.sendCalls.isEmpty)
    }

    @Test func theSocialCommandsHoldWalkAndTurnTheActors() {
        let social = FakeSocialEventPort()
        social.tickResult = [
            .hold(Self.actor), .walk(Self.killer, to: SIMD3(1, 2, 3)),
            .backOff(Self.killer, to: SIMD3(4, 5, 6)),
            .look(Self.actor, at: Self.killer), .stopWalking(Self.killer), .release(Self.actor)
        ]
        host.fakeStoryManager.social = social
        host.fakeAiWorld.movePackageActorResult = .started
        adapter.socialActs.tick()
        #expect(host.fakePackages.holdCommandedCalls == [Self.actor, Self.killer, Self.killer])
        let moves = host.fakeAiWorld.movePackageActorCalls
        #expect(moves.map(\.actor) == [Self.killer, Self.killer])
        #expect(moves.map(\.gait) == [.walk, .walk], "an actor with no preferred speed walks")
        #expect(host.fakeAiWorld.stopPackageActorCalls == [Self.killer])
        #expect(host.fakePackages.releaseCommandedCalls == [Self.killer, Self.actor])
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.actor])
    }

    @Test func theSocialCommandsStandUpFaceAndSheathe() {
        let social = FakeSocialEventPort()
        social.tickResult = [
            .standUp(Self.actor), .face(Self.actor, toward: SIMD3(0, 100, 0)),
            .sheathe(Self.actor)
        ]
        host.fakeStoryManager.social = social
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .zero)
        adapter.socialActs.tick()
        #expect(host.fakeFurniture.standCalls.map(\.actor) == [Self.actor])
        #expect(host.fakeStreamer.actors.turnActorCalls.map(\.heading) == [0])
    }

    /// A finder next to the body never walked to it, and its package goes on after the visit.
    @Test func aStopAtABodyHoldsThePackageUntilTheVisitEnds() {
        adapter.socialActs.run([.halt(Self.actor)])
        #expect(host.fakePackages.holdCommandedCalls == [Self.actor])
        adapter.socialActs.run([.stopWalking(Self.actor)])
        #expect(host.fakePackages.releaseCommandedCalls == [Self.actor])
    }

    @Test func aSocialEventGoesToTheStoryQueue() {
        let social = FakeSocialEventPort()
        var event = StoryEventData(event: "ADIA")
        event.actor1 = Self.actor
        social.tickResult = [.reportStoryEvent(event)]
        host.fakeStoryManager.social = social
        adapter.socialActs.tick()
        #expect(host.fakeStoryManager.sendCalls.map(\.event) == ["ADIA"])
        #expect(social.storyEventAnsweredCalls.isEmpty)
    }

    @Test func aDialogueActivatePackageAsksTheSocialPass() {
        let social = FakeSocialEventPort()
        social.requestConversationResult = true
        host.fakeStoryManager.social = social
        #expect(adapter.requestConversation(speaker: Self.actor, partner: Self.killer))
        #expect(social.requestConversationCalls.map(\.partner) == [Self.killer])
    }

    /// The story event of a murder waits for the dead moment, when the crime is settled.
    @Test func aMurderIsReportedAtTheDeadMoment() {
        host.fakeCrime.killStatusResult = .murder
        adapter.reportDying(victim: Self.actor, killer: Self.killer, isSilent: false)
        #expect(host.fakeCrime.reportMurderCalls.isEmpty)
        #expect(host.fakeStoryManager.sendCalls.isEmpty)
        adapter.reportDeath(victim: Self.actor, killer: Self.killer)
        #expect(host.fakeCrime.reportMurderCalls.map(\.victim) == [Self.actor])
        #expect(host.fakeCrime.reportMurderCalls.map(\.killer) == [Self.killer])
        #expect(host.fakeStoryManager.sendCalls.map(\.event) == ["KILL"])
    }

    @Test func aKillThatIsNoMurderIsAStoryEventAtOnce() {
        host.fakeCrime.killStatusResult = .notMurder
        adapter.reportDying(victim: Self.actor, killer: Self.killer, isSilent: false)
        adapter.reportDeath(victim: Self.actor, killer: Self.killer)
        #expect(host.fakeStoryManager.sendCalls.map(\.event) == ["KILL"])
    }

    @Test func aSilentKillIsNoStoryEvent() {
        host.fakeCrime.killStatusResult = .murder
        adapter.reportDying(victim: Self.actor, killer: Self.killer, isSilent: true)
        adapter.reportDeath(victim: Self.actor, killer: Self.killer)
        #expect(host.fakeStoryManager.sendCalls.isEmpty)
        #expect(host.fakeCrime.reportMurderCalls.count == 1)
    }

    @Test func storyEventsGoToTheStoryManager() {
        var event = StoryEventData(event: "FLAT")
        event.actor1 = Self.actor
        adapter.reportStoryEvent(event)
        adapter.sendStoryEvent(event, answer: nil)
        #expect(host.fakeStoryManager.sendCalls.map(\.actor1) == [Self.actor, Self.actor])
    }

    @Test func aSessionStartRunsTheStartGamePass() {
        host.fakeStoryManager.runSessionStartResult = SessionStartReport()
        adapter.runSessionStart()
        #expect(host.fakeStoryManager.runSessionStartCallCount == 1)
    }

    @Test func aNewGameAsksForItsActorsAtTheirPackagePlaces() {
        host.fakeStoryManager.runSessionStartResult = SessionStartReport()
        adapter.rerunSessionStart()
        #expect(host.fakePackages.placeActorsAtPackagePlacesCallCount == 1)
        #expect(host.fakeDialogue.endCommentWaitCallCount == 1)
    }

    @Test func scenesStartStopAndAnswerThroughTheScenePort() {
        host.fakeScenes.playing = [Self.scene]
        host.fakeScenes.sceneResult = Self.scene
        #expect(adapter.startScene(Self.scene, force: true))
        adapter.stopScene(Self.scene)
        #expect(adapter.isScenePlaying(Self.scene))
        #expect(adapter.currentScene(of: Self.actor) == Self.scene)
        #expect(host.fakeScenes.startCalls.map(\.force) == [true])
        #expect(host.fakeScenes.stopCalls == [Self.scene])
        #expect(host.fakeScenes.sceneCalls == [Self.actor])
    }

    @Test func theConditionContextComesFromTheDialogueWorld() {
        host.fakeDialogueWorld.conditionContextResult = ConditionContext()
        _ = adapter.conditionContext()
        #expect(host.fakeDialogueWorld.conditionContextCallCount == 1)
        #expect(adapter.questStarter != nil)
        #expect(adapter.questRuntime == nil)
    }

    @Test func theNativesForwardToScenesAndFollowers() {
        var story = PapyrusStoryNatives()
        var session = PapyrusSessionNatives()
        host.fakeDialogueWorld.conditionContextResult = ConditionContext()
        adapter.fillStoryNatives(&story, &session)
        story.questStarted?(FormID(0x90))
        story.questFailed?(FormID(0x90))
        story.favorStateChanged?(Self.actor, true)
        _ = session.conditionEvaluator?()
        #expect(host.fakeScenes.questDidStartCalls == [FormID(0x90)])
        #expect(host.fakeFollowerCommandWorld.favorStateChangedCalls.map(\.actor) == [Self.actor])
        #expect(host.fakeDialogueWorld.conditionContextCallCount == 1)
    }

    @Test func socialSightAsksTheAIWorld() {
        host.fakeAiWorld.perceptionHasLineOfSightResult = true
        let one = SocialActor(
            key: Self.actor,
            feet: .zero,
            interruptFlags: nil,
            isDead: false,
            isInScene: false
        )
        #expect(adapter.socialWorlds.socialCanSee(one, one))
        #expect(host.fakeAiWorld.perceptionHasLineOfSightCalls.count == 1)
    }

    /// With a detection runtime its answer counts; without one the line of sight does.
    @Test func socialDetectionAsksThePerceptionRuntimeFirst() {
        host.fakeAiWorld.perceptionHasLineOfSightResult = true
        let one = SocialActor(key: Self.actor, feet: .zero, interruptFlags: nil)
        let other = SocialActor(key: Self.killer, feet: .zero, interruptFlags: nil)
        #expect(adapter.socialWorlds.socialDetects(one, other))
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        #expect(!adapter.socialWorlds.socialDetects(one, other))
        runtime.detectsResult = true
        #expect(adapter.socialWorlds.socialDetects(one, other))
        #expect(runtime.detectsCalls.map(\.target) == [Self.killer, Self.killer])
        #expect(runtime.detectsCalls.map(\.observer) == [Self.actor, Self.actor])
        #expect(!adapter.socialWorlds.socialNotices(one, other))
        runtime.noticesResult = true
        #expect(adapter.socialWorlds.socialNotices(one, other))
        host.fakePerception.runtime = nil
        #expect(adapter.socialWorlds.socialNotices(one, other))
    }

    @Test func theSocialFrameListsActorsAndTheirScenes() throws {
        host.fakeScenes.actorsInScenesResult = [Self.actor]
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.actor, feet: .zero),
            CombatActorObservation(key: Self.killer, feet: .zero, isDead: true)
        ]
        host.fakePackages.sandboxPlaceResult = PackagePlace(point: SIMD3(1, 2, 3), radius: 512)
        let frame = try #require(adapter.socialWorlds.socialFrame(partners: []))
        #expect(frame.actors.first?.talkPlace == SocialTalkPlace(center: [1, 2, 3], radius: 512))
        #expect(frame.actors.map(\.isInScene) == [true, false])
        #expect(frame.actors.map(\.isDead) == [false, true])
        #expect(!frame.isInterior)
        #expect(!frame.playerInConversation)
    }

    @Test func theTalkPlaceReachesByTheKindOfItsCentre() throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.actor, feet: .zero)
        ]
        let kinds: [(PackagePlaceReference.Kind, Float)] = [
            (.furniture, 150), (.marker, 50), (.actor, 100), (.other, 100)
        ]
        for (kind, reach) in kinds {
            host.fakePackages.sandboxPlaceResult = PackagePlace(
                point: .zero, radius: 10,
                reference: PackagePlaceReference(key: Self.killer, kind: kind)
            )
            let frame = try #require(adapter.socialWorlds.socialFrame(partners: []))
            #expect(frame.actors.first?.talkPlace == SocialTalkPlace(
                center: .zero, radius: 10, minimumFlatReach: reach
            ))
        }
    }
}

extension StoryWorldTests {
    /// With no session the search has no origin, and an empty cell gives no candidates.
    @Test func theQuestReferenceSearchReadsTheLoadedCell() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        host.fakeDialogueWorld.conditionContextResult = ConditionContext()
        let search = try #require(adapter.questReferenceSearch())
        #expect(search.origin == nil)
        #expect(search.dead.isEmpty)
        #expect(!search.disables(Self.actor), "a reference outside the cell is not disabled")
    }

    @Test func aQuestReferenceNeedsAPlacedAnchor() {
        #expect(adapter.createQuestReference(
            QuestAliasCreation(aliasID: 0, base: FormID(0x40), anchor: Self.actor)
        ) == nil)
        #expect(host.fakeWorldState.allocateGeneratedKeyCallCount == 0)
    }

    @Test func theQueuedEventsWalkThroughTheStoryManager() {
        #expect(adapter.queueClockSeconds == 0)
        #expect(adapter.storyQueue === host.fakeStoryManager)
    }

    @Test func aRestoredCallAsksTheStoryManagerForItsEvent() {
        host.fakeStoryManager.newestEventNumber = 6
        #expect(adapter.newestStoryEventNumber == 6)
        adapter.awaitStoryEvent(6) { _ in }
        #expect(host.fakeStoryManager.awaitEventCalls == [6])
    }
}
