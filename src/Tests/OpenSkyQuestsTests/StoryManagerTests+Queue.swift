// The story queue over several frames: a waiting fill, a favour event, a script start, and a
// move of the player.

import Foundation
@testable import OpenSkyConditions
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

extension StoryManagerTests {
    private static func waitingWalk() throws -> (StoryManagerCoordinator, QuestWorld) {
        let aliases = (0 ..< 2).map { index in
            QuestFixture.alias(
                id: UInt32(index), name: "Victim",
                fill: QuestFixture.word("ALFE", FourCC("KILL").rawValue)
                    + QuestFixture.word("ALFD", UInt32(StoryEventData.Member.actor2.rawValue))
            )
        }.reduce(Data(), +)
        let quests = try QuestFixture.store(QuestFixture.record(
            formID: 0x0100,
            fields: QuestFixture.editorID("KillFirst") + QuestFixture.general()
                + QuestFixture.marker("ANAM") + aliases
        ))
        let world = QuestWorld(QuestRuntime(store: WorldStateStore(), quests: quests))
        let coordinator = try StoryManagerCoordinator(
            world: world, social: SocialEventCoordinator(world: world), story: story()
        )
        coordinator.send(kill)
        coordinator.send(StoryEventData(event: "CLOC"))
        coordinator.beginQueueFrame()
        world.secondsPerRead = StoryManagerCoordinator.queueBudgetSeconds * 0.6
        coordinator.walkQueue()
        world.secondsPerRead = 0
        return (coordinator, world)
    }

    /// The event stays first in the queue while the fill of its quest waits.
    @Test func aWalkGoesOnInsideTheFillOfItsQuest() throws {
        let (coordinator, world) = try Self.waitingWalk()
        let quests = try #require(world.questRuntime)
        #expect(coordinator.queuedEventCount == 2)
        #expect(try !quests.state(of: Self.first).isRunning)
        coordinator.beginQueueFrame()
        coordinator.walkQueue()
        #expect(coordinator.queuedEventCount == 0)
        #expect(coordinator.firedCounts["KILL"] == 1)
        #expect(try quests.state(of: Self.first).isRunning)
        #expect(try quests.aliasState(of: Self.first).fills.count == 2)
    }

    /// The event goes behind the favour event, but before the others.
    @Test func aPriorityEventSendsTheWaitingEventBehindIt() throws {
        let (coordinator, world) = try Self.waitingWalk()
        coordinator.dropOutrankedWalk()
        #expect(coordinator.nextPriorityOrder == nil)
        coordinator.send(StoryEventData(event: "AFAV"))
        coordinator.dropOutrankedWalk()
        #expect(coordinator.nextPriorityOrder == 1)
        coordinator.beginQueueFrame()
        coordinator.walkQueue()
        #expect(coordinator.recentEvents.map(\.event) == ["KILL", "AFAV", "KILL", "CLOC"])
        #expect(try world.questRuntime?.state(of: Self.first).isRunning == true)
    }

    /// Script starts and favour events share one line, by age.
    @Test func aStartAndAFavourEventShareOneLine() throws {
        let (coordinator, world) = try Self.waitingWalk()
        let quests = try #require(world.questRuntime)
        coordinator.send(StoryEventData(event: "AFAV"))
        #expect(try quests.queueStart(Self.first, stage: nil).start.order == 2)
        coordinator.send(StoryEventData(event: "AFAV"))
        #expect(quests.nextQueueOrder == 4)
    }

    @Test func aMoveOfThePlayerEmptiesTheQueueWithNoBudget() throws {
        let (coordinator, world) = try Self.waitingWalk()
        world.queueClockSeconds += 60
        coordinator.withoutBudget { coordinator.walkQueue() }
        #expect(coordinator.queuedEventCount == 0)
        #expect(!coordinator.queueHasTime)
    }
}
