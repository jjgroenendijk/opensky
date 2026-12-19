// A quest's aliases fill once per run: a later fill call in the same run reads the first
// result, empty or failed, and does not search the world again.

import Foundation
import OpenSkyConditions
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Quest alias fill once per run")
struct QuestAliasFillOnceTests {
    private let quest = FormID(0x0100)
    private let missingBase: UInt32 = 0x0900

    /// Counts the searches the runtime builds; each fill with a match alias builds one.
    private final class SearchCount {
        var searches = 0
    }

    private func runtime(
        flags: UInt16 = 0, aliasFlags: UInt32, count: SearchCount
    ) throws -> (QuestRuntime, ReferenceKey) {
        let isID = DialogueFixture.condition(
            functionIndex: 72, comparisonValue: 1, parameter1: missingBase
        )
        var runtime = try QuestRuntime(
            store: WorldStateStore(),
            quests: QuestFixture.store(QuestFixture.record(
                formID: quest.rawValue,
                fields: QuestFixture.editorID("FillOnce") + QuestFixture.general(flags: flags)
                    + QuestFixture.marker("ANAM")
                    + QuestFixture.alias(id: 0, name: "Thing", flags: aliasFlags, extras: isID)
            ))
        )
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.installCore(into: &registry)
        runtime.referenceSearch = {
            count.searches += 1
            return QuestReferenceSearch(
                references: .empty, origin: nil, context: ConditionContext().using(registry)
            )
        }
        return try (runtime, #require(runtime.quests.key(for: quest)))
    }

    /// An optional alias with no match leaves the table empty. The later steps of the
    /// start, such as attaching the scripts, do not search again.
    @Test func anEmptyFillIsNotSearchedAgainInTheSameRun() throws {
        let count = SearchCount()
        let (runtime, key) = try runtime(aliasFlags: 0x22, count: count)
        try runtime.startQuest(quest)
        try runtime.fillAliases(of: #require(runtime.quests.quest(quest)), key: key)
        try runtime.startQuest(quest)
        #expect(count.searches == 1)
        #expect(try runtime.aliasState(of: quest).isEmpty)
    }

    /// A stop clears the table, so the next start is a new run and searches again.
    @Test func aRestartSearchesAgain() throws {
        let count = SearchCount()
        let (runtime, _) = try runtime(aliasFlags: 0x22, count: count)
        try runtime.startQuest(quest)
        try runtime.stopQuest(quest)
        try runtime.startQuest(quest)
        #expect(count.searches == 2)
    }

    /// A load or a new game replaces the store, so the running quest fills again.
    @Test func aRestoredStoreSearchesAgain() throws {
        let count = SearchCount()
        let (runtime, key) = try runtime(aliasFlags: 0x22, count: count)
        try runtime.startQuest(quest)
        runtime.store.restore(from: .empty)
        try runtime.startQuest(quest)
        try runtime.fillAliases(of: #require(runtime.quests.quest(quest)), key: key)
        #expect(count.searches == 2)
    }

    /// A start-game-enabled quest runs from its baseline. When its required alias cannot
    /// fill, each later fill call fails the same way without a new search.
    @Test func aFailedFillOfARunningQuestFailsAgainWithoutASearch() throws {
        let count = SearchCount()
        let (runtime, key) = try runtime(flags: 0x0001, aliasFlags: 0x20, count: count)
        let record = try #require(runtime.quests.quest(quest))
        #expect(throws: QuestError.self) { try runtime.fillAliases(of: record, key: key) }
        #expect(throws: QuestError.self) { try runtime.fillAliases(of: record, key: key) }
        #expect(count.searches == 1)
    }

    /// A stopped quest whose start failed stays stopped, so its next start searches again.
    @Test func aFailedStartSearchesAgainOnTheNextStart() throws {
        let count = SearchCount()
        let (runtime, _) = try runtime(aliasFlags: 0x20, count: count)
        #expect(throws: QuestError.self) { try runtime.startQuest(quest) }
        #expect(throws: QuestError.self) { try runtime.startQuest(quest) }
        #expect(count.searches == 2)
    }
}
