// The story-manager walk over a synthetic tree: Root, a KILL event node, a quest
// node with two quests, and a fallback quest node after it.

import Foundation
@testable import OpenSkyConditions
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct StoryManagerTests {
    static let first = FormID(0x0100)
    static let second = FormID(0x0101)
    static let victim = ReferenceKey.plugin(name: "test.esm", objectID: 0x0500)
    static let hour = 3600.0

    static func quests() throws -> QuestStore {
        let victimAlias = QuestFixture.alias(
            id: 0, name: "Victim",
            fill: QuestFixture.word("ALFE", FourCC("KILL").rawValue)
                + QuestFixture.word("ALFD", UInt32(StoryEventData.Member.actor2.rawValue))
        )
        return try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("KillFirst")
                    + QuestFixture.general() + QuestFixture.stage(10, flags: 0x02) + victimAlias
            )
                + QuestFixture.record(
                    formID: 0x0101,
                    fields: QuestFixture.editorID("KillSecond")
                        + QuestFixture.general()
                )
                + QuestFixture.record(
                    formID: 0x0102,
                    fields: QuestFixture.editorID("KillFallback")
                        + QuestFixture.general()
                )
        )
    }

    static func story(flags: UInt32 = 0, questsToRun: UInt32 = 1) throws -> StoryManagerStore {
        try StoryManagerStore(plugins: [("Test.esm", ESMFixture.plugin(records: [
            ESMFixture.recordBytes(
                "SMBN",
                formID: 0x50,
                fields: [("EDID", ESMFixture.zstring("Root"))]
            ),
            ESMFixture.recordBytes("SMEN", formID: 0x51, fields: [
                ("EDID", ESMFixture.zstring("KillEvent")), ("PNAM", ESMFixture.u32(0x50)),
                ("ENAM", Data("KILL".utf8))
            ]),
            ESMFixture.recordBytes("SMQN", formID: 0x52, fields: [
                ("EDID", ESMFixture.zstring("KillQuests")), ("PNAM", ESMFixture.u32(0x51)),
                ("DNAM", ESMFixture.u32(flags)), ("MNAM", ESMFixture.u32(questsToRun)),
                ("NNAM", ESMFixture.u32(0x100)), ("FNAM", ESMFixture.u32(0)),
                ("RNAM", ESMFixture.f32(24)), ("NNAM", ESMFixture.u32(0x101))
            ]),
            ESMFixture.recordBytes("SMQN", formID: 0x53, fields: [
                ("EDID", ESMFixture.zstring("KillFallbackNode")), ("PNAM", ESMFixture.u32(0x51)),
                ("SNAM", ESMFixture.u32(0x52)), ("NNAM", ESMFixture.u32(0x102))
            ])
        ]))])
    }

    static func runtime(
        _ store: WorldStateStore,
        story: StoryManagerStore,
        hours: Double = 0
    ) throws -> StoryManagerRuntime {
        var context = ConditionContext()
        context.clock = GameClock(totalGameSeconds: hours * hour)
        return try StoryManagerRuntime(
            store: store,
            quests: QuestRuntime(store: store, quests: quests()),
            story: story,
            context: context.using(ConditionFunctionRegistry())
        )
    }

    static var kill: StoryEventData {
        var event = StoryEventData(event: "KILL")
        event.actor2 = victim
        return event
    }

    /// The first quest of the first node starts, fills its alias from the
    /// event, runs its start-up stage, and consumes the event.
    @Test func theFirstQuestNodeStartsOneQuestAndConsumesTheEvent() throws {
        let store = WorldStateStore()
        let runtime = try Self.runtime(store, story: Self.story())
        let walk = runtime.fire(Self.kill)
        #expect(walk.startedQuests == [Self.first])
        #expect(walk.steps.map(\.outcome) == [
            .entered, .entered, .questStarted(Self.first),
            .questRejected(Self.second, .limitReached), .consumed
        ])
        #expect(try runtime.quests.state(of: Self.first).isStageDone(10))
        #expect(try runtime.quests.aliasState(of: Self.first).reference(forAlias: 0) == Self.victim)
        #expect(runtime.state(of: Self.first)?.startCount == 1)
    }

    @Test func numQuestsToRunStartsSeveral() throws {
        let runtime = try Self.runtime(
            WorldStateStore(), story: Self.story(flags: 0x0004_0000, questsToRun: 2)
        )
        #expect(runtime.fire(Self.kill).startedQuests == [Self.first, Self.second])
    }

    /// A running quest is passed over with its reason, and the next one starts.
    @Test func aRunningQuestIsRejectedWithItsReason() throws {
        let store = WorldStateStore()
        let runtime = try Self.runtime(store, story: Self.story())
        try runtime.quests.startQuest(Self.first)
        let walk = runtime.fire(Self.kill)
        #expect(walk.steps.map(\.outcome).contains(.questRejected(Self.first, .alreadyRunning)))
        #expect(walk.startedQuests == [Self.second])
    }

    /// Hours until reset hold a quest back, also after a restore, until they pass.
    @Test func hoursUntilResetHoldAcrossARestore() throws {
        let store = WorldStateStore()
        let story = try Self.story()
        let runtime = try Self.runtime(store, story: story)
        runtime.fire(Self.kill)
        try runtime.quests.stopQuest(Self.first)

        let restored = WorldStateStore()
        restored.restore(from: store.snapshot())
        let early = try Self.runtime(restored, story: story, hours: 23).fire(Self.kill)
        #expect(early.steps.map(\.outcome).contains(.questRejected(Self.first, .resetPending)))
        #expect(early.startedQuests == [Self.second])

        let late = try Self.runtime(restored, story: story, hours: 25)
        try late.quests.stopQuest(Self.second)
        #expect(late.fire(Self.kill).startedQuests == [Self.first])
        #expect(late.state(of: Self.first)?.startCount == 2)
    }

    /// An event with no node walks nothing.
    @Test func anEventWithoutNodesStartsNothing() throws {
        let runtime = try Self.runtime(WorldStateStore(), story: Self.story())
        let walk = runtime.fire(StoryEventData(event: "CLOC"))
        #expect(walk.steps.isEmpty)
        #expect(walk.startedQuests.isEmpty)
    }

    @Test func eventNodesAreFoundUnderTheRootBranch() throws {
        let story = try Self.story()
        #expect(story.events == ["KILL"])
        #expect(story.roots(forEvent: "KILL").map(\.record.editorID) == ["KillEvent"])
    }

    private final class QuestWorld: StoryManagerWorld, SocialEventWorld {
        let questRuntime: QuestRuntime?

        init(_ runtime: QuestRuntime) {
            questRuntime = runtime
        }

        var questStarter: (any QuestStarting)? {
            nil
        }

        func conditionContext() -> ConditionContext {
            ConditionContext().using(ConditionFunctionRegistry())
        }

        func socialFrame(partners _: [ReferenceKey]) -> SocialFrame? {
            nil
        }

        func socialCanSee(_: SocialActor, _: SocialActor) -> Bool {
            false
        }
    }

    /// The coordinator keeps each quest a walk passed over, for the `state story` read.
    @Test func theCoordinatorKeepsTheRejectedQuests() throws {
        let store = WorldStateStore()
        let world = try QuestWorld(QuestRuntime(store: store, quests: Self.quests()))
        let coordinator = try StoryManagerCoordinator(
            world: world, social: SocialEventCoordinator(world: world), story: Self.story()
        )
        #expect(coordinator.fire(Self.kill)?.startedQuests == [Self.first])
        #expect(coordinator.recentRejections == [StoryRejectedQuest(
            event: "KILL", quest: Self.second, reason: .limitReached
        )])
    }
}
