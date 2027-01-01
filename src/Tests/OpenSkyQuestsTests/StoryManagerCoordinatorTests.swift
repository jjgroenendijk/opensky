// The coordinator's record of fired events, and the `QSTR` event that walks no node.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyWorldState
import Testing

@MainActor
struct StoryManagerCoordinatorTests {
    private final class NoWorld: StoryManagerWorld, SocialEventWorld {
        var questRuntime: QuestRuntime?

        var questStarter: (any QuestStarting)? {
            nil
        }

        var queueClockSeconds = 0.0

        func conditionContext() -> ConditionContext {
            ConditionContext()
        }

        func socialFrame(partners _: [ReferenceKey]) -> SocialFrame? {
            nil
        }

        func socialCanSee(_: SocialActor, _: SocialActor) -> Bool {
            false
        }

        func socialDetects(_: SocialActor, _: SocialActor) -> Bool {
            false
        }

        func socialNotices(_: SocialActor, _: SocialActor) -> Bool {
            false
        }
    }

    private func coordinator() -> (StoryManagerCoordinator, NoWorld) {
        let world = NoWorld()
        return (
            StoryManagerCoordinator(
                world: world, social: SocialEventCoordinator(world: world), story: nil
            ),
            world
        )
    }

    /// Without a quest runtime the pass has nothing to start.
    @Test func aSessionStartWithoutQuestsStartsNothing() {
        let (story, _) = coordinator()
        #expect(story.runSessionStart() == .empty)
        #expect(story.sessionStart == .empty)
    }

    @Test func firedEventsAreCountedAndTheNewestKept() {
        let (story, _) = coordinator()
        for _ in 0 ..< 20 {
            story.fire(.payFine(
                guardActor: nil, crimeFaction: .plugin(name: "test.esm", objectID: 0x10), bounty: 40
            ))
        }
        story.fire(.questStart(FormID(0x0100)))

        #expect(story.firedCounts["PFIN"] == 20)
        #expect(story.firedCounts["QSTR"] == 1)
        #expect(story.recentEvents.count == StoryManagerCoordinator.recentEventLimit)
        #expect(story.recentEvents.last?.quest == FormID(0x0100))
    }

    @Test func aVoicePowerAndATrespassCarryTheirData() {
        let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x20)
        let power = StoryEventData.newVoicePower(actor: actor, power: FormID(0x0300))
        #expect(power.event == "NVPE")
        #expect(power.actor1 == actor)
        #expect(power.form == FormID(0x0300))
        let trespass = StoryEventData.trespass(witness: actor, location: nil, crimeGold: 5)
        #expect(trespass.event == "TRES")
        #expect(trespass.actor1 == actor)
        #expect(trespass.actor2 == .player)
        #expect(trespass.value1 == 5)
    }

    /// Favour events go before the others, which keep their order.
    @Test func favourEventsWalkFirst() {
        let (story, _) = coordinator()
        for code in ["KILL", "AFAV", "CLOC"] as [FourCC] {
            story.send(StoryEventData(event: code))
        }
        story.beginQueueFrame()
        story.walkQueue()
        #expect(story.recentEvents.map(\.event) == ["AFAV", "KILL", "CLOC"])
    }

    @Test func theQueueStopsWhenTheTimeOfTheFrameIsUsedUp() {
        let (story, world) = coordinator()
        story.send(StoryEventData(event: "KILL")) { _ in
            world.queueClockSeconds += StoryManagerCoordinator.queueBudgetSeconds
        }
        story.send(StoryEventData(event: "CLOC"))
        story.beginQueueFrame()
        story.walkQueue()
        #expect(story.queuedEventCount == 1)
        story.beginQueueFrame()
        story.walkQueue()
        #expect(story.queuedEventCount == 0)
    }

    @Test func anEventSentByAWalkWaitsForTheNextFrame() {
        let (story, _) = coordinator()
        story.send(StoryEventData(event: "KILL")) { _ in
            story.send(StoryEventData(event: "CLOC"))
        }
        story.beginQueueFrame()
        story.walkQueue()
        #expect(story.recentEvents.map(\.event) == ["KILL"])
        #expect(story.queuedEventCount == 1)
    }

    @Test func aQuestStartIsCountedAndNotQueued() {
        let (story, _) = coordinator()
        story.send(.questStart(FormID(0x0100)))
        #expect(story.queuedEventCount == 0)
        #expect(story.firedCounts["QSTR"] == 1)
    }

    @Test func aQuestStartWalksNoNode() {
        let (story, _) = coordinator()
        #expect(story.fire(.questStart(FormID(0x0100))) == nil)
    }

    /// The queue is world state, so a load brings it to another session, where the call that
    /// waits asks for its event by number.
    @Test func theWaitingEventsSurviveALoad() throws {
        let (story, world) = coordinator()
        let runtime = try QuestRuntime(store: WorldStateStore(), quests: StoryManagerTests.quests())
        world.questRuntime = runtime
        story.send(StoryEventData(event: "KILL"))
        story.send(StoryEventData(event: "AFAV"))
        #expect(story.newestEventNumber == 2)

        let (loaded, other) = coordinator()
        let store = WorldStateStore()
        store.restore(from: runtime.store.snapshot())
        other.questRuntime = try QuestRuntime(store: store, quests: StoryManagerTests.quests())
        _ = loaded.runSessionStart()
        #expect(loaded.queuedEventCount == 2)
        var answers: [String] = []
        loaded.awaitEvent(1) { answers.append("kill \($0)") }
        loaded.awaitEvent(9) { answers.append("gone \($0)") }
        #expect(answers == ["gone false"])
        loaded.beginQueueFrame()
        loaded.walkQueue()
        #expect(loaded.recentEvents.map(\.event) == ["AFAV", "KILL"])
        #expect(answers == ["gone false", "kill false"])
        #expect(loaded.queuedEventCount == 0)
    }

    /// A damaged save can hold the highest number; the next event must not crash the game.
    @Test func theNumberAfterTheHighestStartsAgain() throws {
        let (story, world) = coordinator()
        let store = WorldStateStore()
        var state = StoryManagerState()
        state.newestNumber = .max
        store.set(state, for: .player)
        world.questRuntime = try QuestRuntime(store: store, quests: StoryManagerTests.quests())
        story.send(StoryEventData(event: "KILL"))
        #expect(story.newestEventNumber == 0)
        #expect(story.queuedEventCount == 1)
    }

    @Test func everybodyStopsWatchingAtOnce() {
        let world = NoWorld()
        let social = SocialEventCoordinator(world: world)
        var state = SocialState()
        state.spectators = [
            .generated(1): SocialSpectator(threats: [], startedAt: 0),
            .generated(2): SocialSpectator(threats: [], startedAt: 0)
        ]
        social.restore(state)
        social.endWatches()
        #expect(social.state.spectators.isEmpty)
        withExtendedLifetime(world) {}
    }
}

extension StoryManagerCoordinatorTests {
    @Test func noWaitingPriorityEventIsAFinishedWalk() {
        #expect(coordinator().0.walkPriorityEvent())
    }
}
