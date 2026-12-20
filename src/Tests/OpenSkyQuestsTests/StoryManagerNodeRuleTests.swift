// The quest node rules of the story manager: the reset wait and "do all before
// repeating" (docs/skyrim/quests/story-manager.md#reset-wait).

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
@Suite("Story manager quest node rules")
struct StoryManagerNodeRuleTests {
    private static let first = FormID(0x0100)
    private static let second = FormID(0x0101)

    private static func quests() throws -> QuestStore {
        try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("First") + QuestFixture.general()
            ) + QuestFixture.record(
                formID: 0x0101, fields: QuestFixture.editorID("Second") + QuestFixture.general()
            )
        )
    }

    /// One quest node under a `KILL` event. `firstEntry` follows the first quest.
    private static func story(
        flags: UInt32 = 0, firstEntry: [(String, Data)] = []
    ) throws -> StoryManagerStore {
        let quests = [("NNAM", ESMFixture.u32(0x100))] + firstEntry
            + [("NNAM", ESMFixture.u32(0x101))]
        return try StoryManagerStore(plugins: [("Test.esm", ESMFixture.plugin(records: [
            ESMFixture.recordBytes("SMBN", formID: 0x50, fields: []),
            ESMFixture.recordBytes("SMEN", formID: 0x51, fields: [
                ("PNAM", ESMFixture.u32(0x50)), ("ENAM", Data("KILL".utf8))
            ]),
            ESMFixture.recordBytes("SMQN", formID: 0x52, fields: [
                ("PNAM", ESMFixture.u32(0x51)), ("DNAM", ESMFixture.u32(flags))
            ] + quests)
        ]))])
    }

    private static func runtime(
        _ store: WorldStateStore, story: StoryManagerStore, hours: Double = 0
    ) throws -> StoryManagerRuntime {
        var context = ConditionContext()
        context.clock = GameClock(totalGameSeconds: hours * 3600)
        return try StoryManagerRuntime(
            store: store,
            quests: QuestRuntime(store: store, quests: quests()),
            story: story,
            context: context.using(ConditionFunctionRegistry())
        )
    }

    private static let kill = StoryEventData(event: "KILL")

    /// Starts what the event picks at `hours`, stops it, and returns it.
    private static func round(
        _ store: WorldStateStore, _ story: StoryManagerStore, hours: Double
    ) throws -> [FormID] {
        let runtime = try runtime(store, story: story, hours: hours)
        let started = runtime.fire(kill).startedQuests
        for quest in started {
            try runtime.quests.stopQuest(quest)
        }
        return started
    }

    @Test func theFullDayFlagWaitsTwentyFourHours() throws {
        let story = try Self.story(firstEntry: [("FNAM", ESMFixture.u32(1))])
        let store = WorldStateStore()
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
        #expect(try Self.round(store, story, hours: 23) == [Self.second])
        #expect(try Self.round(store, story, hours: 24) == [Self.first])
    }

    @Test func hoursUntilResetReplaceTheFullDay() throws {
        let story = try Self.story(firstEntry: [
            ("FNAM", ESMFixture.u32(1)), ("RNAM", ESMFixture.f32(12))
        ])
        let store = WorldStateStore()
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
        #expect(try Self.round(store, story, hours: 12) == [Self.first])
    }

    @Test func anEntryWithNeitherFieldHasNoWait() throws {
        let story = try Self.story(firstEntry: [("FNAM", ESMFixture.u32(0))])
        let store = WorldStateStore()
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
    }

    /// Each quest runs once; then the node forgets its starts and begins again.
    @Test func doAllBeforeRepeatingGoesThroughEveryQuest() throws {
        let story = try Self.story(flags: 0x0001_0000)
        let store = WorldStateStore()
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
        #expect(try Self.round(store, story, hours: 1) == [Self.second])
        #expect(try Self.round(store, story, hours: 2) == [Self.first])
    }

    /// A quest that waits to reset keeps the node from forgetting its starts.
    @Test func aResetWaitHoldsTheRound() throws {
        let story = try Self.story(
            flags: 0x0001_0000, firstEntry: [("RNAM", ESMFixture.f32(48))]
        )
        let store = WorldStateStore()
        #expect(try Self.round(store, story, hours: 0) == [Self.first])
        #expect(try Self.round(store, story, hours: 1) == [Self.second])
        let third = try Self.runtime(store, story: story, hours: 2).fire(Self.kill)
        #expect(third.startedQuests.isEmpty)
        #expect(third.steps.map(\.outcome).contains(.questRejected(Self.first, .startedBefore)))
    }
}
