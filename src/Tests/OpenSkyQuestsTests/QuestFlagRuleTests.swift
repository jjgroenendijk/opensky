// A log entry's next quest, the quest's own copies of its text globals, and an alias
// that creates its reference disabled (docs/engine/quest-flags.md).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Quest flag rules")
struct QuestFlagRuleTests {
    private let quest = FormID(0x0100)
    private let next = FormID(0x0200)
    private let gold = FormID(0x0300)
    private let marker = ReferenceKey.plugin(name: "test.esm", objectID: 0x0500)

    /// Stage 10 completes the quest with text and names the next quest. Stage 20
    /// does the same without text, and stage 30 has text but does not complete.
    private func runtime(
        _ store: WorldStateStore = WorldStateStore(), nextFlags: UInt16 = 0, aliasFlags: UInt32 = 0
    ) throws -> QuestRuntime {
        let nextQuest = QuestFixture.word("NAM0", 0x0200)
        var first = QuestFixture.editorID("First")
        first += QuestFixture.general(flags: 0, type: 1)
        first += QuestFixture.word("QTGL", 0x0300)
        first += QuestFixture.stage(10)
        first += QuestFixture.logEntry(flags: 0x01, text: "done") + nextQuest
        first += QuestFixture.stage(20)
        first += QuestFixture.logEntry(flags: 0x01) + nextQuest
        first += QuestFixture.stage(30)
        first += QuestFixture.logEntry(text: "more") + nextQuest
        first += QuestFixture.marker("ANAM")
        first += QuestFixture.alias(id: 0, name: "Start", fill: QuestFixture.word("ALFR", 0x0500))
        first += QuestFixture.alias(
            id: 1, name: "Made", flags: aliasFlags, fill: QuestFixture.word("ALCO", 0x0700),
            extras: QuestFixture.word("ALCA", 0)
        )
        var second = QuestFixture.editorID("Second")
        second += QuestFixture.general(flags: nextFlags)
        let records = QuestFixture.record(formID: 0x0100, fields: first)
            + QuestFixture.record(formID: 0x0200, fields: second)
        let quests = try QuestFixture.store(records)
        return QuestRuntime(store: store, quests: quests)
    }

    private func queued(_ quests: QuestRuntime) -> [FormID] {
        quests.pendingStarts().map(\.quest.formID)
    }

    // MARK: - Next quest

    @Test func aCompletingEntryWithTextQueuesItsNextQuest() throws {
        let quests = try runtime()
        try quests.setStage(10, on: quest)
        #expect(queued(quests) == [next])
        #expect(try !quests.state(of: next).isRunning)
    }

    @Test func anEntryWithoutTextStartsNothing() throws {
        let quests = try runtime()
        try quests.setStage(20, on: quest)
        #expect(queued(quests).isEmpty)
    }

    @Test func anEntryThatDoesNotCompleteStartsNothing() throws {
        let quests = try runtime()
        try quests.setStage(30, on: quest)
        #expect(queued(quests).isEmpty)
    }

    @Test func aRunningNextQuestIsLeftAlone() throws {
        let quests = try runtime()
        try quests.startQuest(next)
        try quests.setStage(10, on: quest)
        #expect(queued(quests).isEmpty)
    }

    /// A stage that is already done adds no journal entry, so it starts nothing.
    @Test func aRepeatedStageStartsNothing() throws {
        let quests = try runtime()
        try quests.setStage(10, on: quest)
        try quests.prepareStart(next)
        try quests.beginStartUp(next)
        try quests.finishStart(next)
        try quests.stopQuest(next)
        try quests.setStage(10, on: quest)
        #expect(queued(quests).isEmpty)
    }

    // MARK: - Text globals

    @Test func aStartCopiesEachListedGlobal() throws {
        var quests = try runtime()
        quests.globalValue = { _ in 100 }
        try quests.startQuest(quest)
        quests.globalValue = { _ in 250 }
        #expect(quests.textGlobalValue(gold, on: quest) == 100)
        #expect(try quests.updateInstanceGlobal(gold, on: quest))
        #expect(quests.textGlobalValue(gold, on: quest) == 250)
    }

    @Test func aGlobalOffTheListHasNoTextValue() throws {
        var quests = try runtime()
        quests.globalValue = { _ in 7 }
        try quests.startQuest(quest)
        #expect(quests.textGlobalValue(FormID(0x0301), on: quest) == nil)
        #expect(try !quests.updateInstanceGlobal(FormID(0x0301), on: quest))
    }

    /// A quest that never started holds no copy, so its tag shows the current value.
    @Test func aQuestWithoutCopiesShowsTheCurrentValue() throws {
        var quests = try runtime()
        quests.globalValue = { _ in 7 }
        #expect(quests.textGlobalValue(gold, on: quest) == 7)
        #expect(try !quests.updateInstanceGlobal(gold, on: quest))
        #expect(try quests.updateInstanceGlobal(gold, on: quest))
    }

    // MARK: - Created disabled

    @Test func anInitiallyDisabledAliasDisablesWhatItCreates() throws {
        let store = WorldStateStore()
        var quests = try runtime(store, aliasFlags: 0x8000)
        quests.referenceCreator = { _, _ in .generated(7) }
        try quests.startQuest(quest)
        #expect(store.component(ReferenceEnableState.self, for: .generated(7)) == .disabled)
    }

    @Test func aCreatedReferenceStaysEnabledWithoutTheFlag() throws {
        let store = WorldStateStore()
        var quests = try runtime(store)
        quests.referenceCreator = { _, _ in .generated(7) }
        try quests.startQuest(quest)
        #expect(store.component(ReferenceEnableState.self, for: .generated(7)) == nil)
    }
}
