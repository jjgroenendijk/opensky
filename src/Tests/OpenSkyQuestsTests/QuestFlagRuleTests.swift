// A log entry's next quest, the quest's own copies of its text globals, and an alias
// that creates its reference disabled (docs/skyrim/quests/flags.md).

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
        _ store: WorldStateStore = WorldStateStore(), nextFlags: UInt16 = 0, aliasFlags: UInt32 = 0,
        startFlags: UInt32 = 0, firstFlags: UInt16 = 0
    ) throws -> QuestRuntime {
        let nextQuest = QuestFixture.word("NAM0", 0x0200)
        var first = QuestFixture.editorID("First")
        first += QuestFixture.general(flags: firstFlags, type: 1)
        first += QuestFixture.word("QTGL", 0x0300)
        first += QuestFixture.stage(10)
        first += QuestFixture.logEntry(flags: 0x01, text: "done") + nextQuest
        first += QuestFixture.stage(20)
        first += QuestFixture.logEntry(flags: 0x01) + nextQuest
        first += QuestFixture.stage(30)
        first += QuestFixture.logEntry(text: "more") + nextQuest
        first += QuestFixture.stage(40, flags: 0x08)
        first += QuestFixture.objective(1, text: "Go")
        first += QuestFixture.marker("ANAM")
        first += QuestFixture.alias(
            id: 0, name: "Start", flags: startFlags, fill: QuestFixture.word("ALFR", 0x0500)
        )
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
        try quests.prepareStart(next, event: nil)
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

    /// A quest that runs from the start of the game copied the plugins' values.
    @Test func aQuestRunningFromTheStartShowsThePluginsValue() throws {
        var quests = try runtime(firstFlags: 0x0001)
        quests.globalValue = { _ in 250 }
        quests.authoredGlobalValue = { _ in 100 }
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

    /// A stop deletes the copies, unless a reached stage has flag `0x08` or an objective
    /// is still displayed. Then a tag shows the value from the start.
    @Test(arguments: [(UInt16?.none, false, false), (40, false, true), (nil, true, true)])
    func aStopKeepsTheCopiesOnlyWhenTheRunSaysSo(stage: UInt16?, objective: Bool, keeps: Bool)
        throws
    {
        var quests = try runtime()
        quests.globalValue = { _ in 100 }
        try quests.startQuest(quest)
        if let stage {
            try quests.setStage(stage, on: quest)
        }
        if objective {
            try quests.setObjectiveDisplayed(1, on: quest)
        }
        quests.globalValue = { _ in 250 }
        try quests.stopQuest(quest)
        #expect(quests.textGlobalValue(gold, on: quest) == (keeps ? 100 : 250))
    }

    /// A quest that never started holds no copy, so its tag shows the current value.
    @Test func aQuestWithoutCopiesShowsTheCurrentValue() throws {
        var quests = try runtime()
        quests.globalValue = { _ in 7 }
        #expect(quests.textGlobalValue(gold, on: quest) == 7)
        #expect(try !quests.updateInstanceGlobal(gold, on: quest))
        #expect(try quests.updateInstanceGlobal(gold, on: quest))
    }

    // MARK: - Stored text

    /// A "stores text" alias stores its base object at the start and at each fill. The
    /// stop deletes it with the rest of the instance data.
    @Test func aStoresTextAliasKeepsItsBaseForTheRun() throws {
        var quests = try runtime(startFlags: 0x100)
        let other = ReferenceKey.plugin(name: "test.esm", objectID: 0x0501)
        quests.aliasBaseObject = { $0 == marker ? FormID(0x42) : FormID(0x43) }
        try quests.startQuest(quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == FormID(0x42))
        try quests.forceAlias(0, to: other, on: quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == FormID(0x43))
        try quests.forceAlias(1, to: other, on: quest)
        #expect(quests.storedAliasObject(alias: 1, in: quest) == nil)
        try quests.stopQuest(quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == nil)
    }

    /// Only a force stores a new object; a clear keeps the old one.
    @Test func aClearedAliasKeepsItsStoredObject() throws {
        var quests = try runtime(startFlags: 0x100)
        quests.aliasBaseObject = { _ in FormID(0x42) }
        try quests.startQuest(quest)
        try quests.forceAlias(0, to: nil, on: quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == FormID(0x42))
    }

    @Test func aForcedLocationIsStored() throws {
        var quests = try runtime(startFlags: 0x100)
        let location = ResolvedFormID(plugin: "test.esm", objectID: 0x900)
        quests.aliasLocationObject = { $0 == location ? FormID(0x900) : nil }
        try quests.startQuest(quest)
        try quests.forceLocationAlias(0, to: location, on: quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == FormID(0x900))
    }

    @Test func anAliasWithoutTheFlagStoresNothing() throws {
        var quests = try runtime()
        quests.aliasBaseObject = { _ in FormID(0x42) }
        try quests.startQuest(quest)
        #expect(quests.storedAliasObject(alias: 0, in: quest) == nil)
    }

    // MARK: - Created disabled

    @Test func anInitiallyDisabledAliasDisablesWhatItCreates() throws {
        let store = WorldStateStore()
        var quests = try runtime(store, aliasFlags: 0x8000)
        quests.referenceCreator = { _ in .generated(7) }
        try quests.startQuest(quest)
        #expect(store.component(ReferenceEnableState.self, for: .generated(7)) == .disabled)
    }

    @Test func aCreatedReferenceStaysEnabledWithoutTheFlag() throws {
        let store = WorldStateStore()
        var quests = try runtime(store)
        quests.referenceCreator = { _ in .generated(7) }
        try quests.startQuest(quest)
        #expect(store.component(ReferenceEnableState.self, for: .generated(7)) == nil)
    }

    @Test func aNewStartTakesTheCompletionBack() throws {
        let store = WorldStateStore()
        let quests = try runtime(store)
        try quests.startQuest(quest)
        try quests.setStage(10, on: quest)
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 1)
        try quests.stopQuest(quest)
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 1)
        try quests.prepareStart(quest, event: nil)
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 0)
        try quests.prepareStart(quest, event: nil)
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 0)
    }

    @Test func aResetTakesTheCompletionBack() throws {
        let store = WorldStateStore()
        let quests = try runtime(store)
        try quests.startQuest(quest)
        try quests.setStage(10, on: quest)
        let stat = try #require(MiscStats.completionStat(for: .mainQuest))
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 1)
        #expect(store.miscStats.value(stat) == 1)
        try quests.resetQuest(quest)
        #expect(store.miscStats.value(MiscStats.questsCompleted) == 0)
        #expect(store.miscStats.value(stat) == 0)
    }
}
