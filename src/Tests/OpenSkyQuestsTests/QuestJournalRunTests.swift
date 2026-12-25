// The journal's list over the runs of a quest: its order, the rows of older runs, and the
// limit. The rules are in docs/skyrim/ui/journal.md#what-a-row-shows.

import Foundation
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct QuestJournalRunTests {
    private let told = FormID(0x0100)
    private let plain = FormID(0x0200)
    private static let key = ReferenceKey.plugin(name: "test.esm", objectID: 0x0100)

    /// `Told` has log text, so each start is a run of its own. `Plain` has none.
    private func runtime() throws -> QuestRuntime {
        try QuestRuntime(store: WorldStateStore(), quests: QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("Told") + QuestFixture.general(type: 1)
                    + QuestFixture.stage(10) + QuestFixture.logEntry(text: "ten")
                    + QuestFixture.stage(90) + QuestFixture.logEntry(flags: 0x02, text: "over")
                    + QuestFixture.objective(10, text: "Go")
                    + QuestFixture.objective(20, text: "Return")
            ) + QuestFixture.record(
                formID: 0x0200,
                fields: QuestFixture.editorID("Plain") + QuestFixture.general(type: 1)
                    + QuestFixture.objective(5, text: "Wait")
            )
        ))
    }

    private func start(_ id: FormID, _ quests: QuestRuntime) throws {
        try quests.queueStart(id, stage: nil)
        try quests.prepareStart(id, event: nil)
        try quests.beginStartUp(id)
        try quests.finishStart(id)
    }

    private func names(_ quests: QuestRuntime) -> [String] {
        quests.journalRows().map { "\($0.quest.editorID ?? "")\($0.run)" }
    }

    @Test func theNewestDrawnObjectiveDecidesThePlace() throws {
        let quests = try runtime()
        try start(told, quests)
        try start(plain, quests)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.setObjectiveDisplayed(5, true, on: plain)
        #expect(names(quests) == ["Plain0", "Told1"])
        try quests.setObjectiveDisplayed(20, true, on: told)
        #expect(names(quests) == ["Told1", "Plain0"])
        try quests.setObjectiveDisplayed(20, false, on: told)
        #expect(names(quests) == ["Plain0", "Told1"])
        try quests.setObjectiveDisplayed(20, true, on: told)
        #expect(names(quests) == ["Told1", "Plain0"], "a shown objective keeps its entry")
    }

    @Test func anOlderRunKeepsItsOwnData() throws {
        let quests = try runtime()
        try start(told, quests)
        try quests.setStage(10, on: told)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.stopQuest(told)
        #expect(names(quests) == ["Told1"])
        #expect(quests.journalRows().first?.state.isCompleted == false)

        try start(told, quests)
        try quests.setObjectiveDisplayed(20, true, on: told)
        let rows = quests.journalRows()
        #expect(rows.map(\.run) == [2, 1])
        #expect(rows.first?.older == nil)
        #expect(rows.first?.state.objectives.map(\.index) == [20])
        #expect(rows.first?.state.isCompleted == false)
        let older = try #require(rows.last)
        #expect(older.older?.number == 1)
        #expect(older.state.isCompleted)
        #expect(older.state.journalLog == QuestJournalLog(stage: 10, items: [0]))
        #expect(older.state.objective(10) == QuestObjectiveState(index: 10, isDisplayed: true))
    }

    @Test func anOlderRunKeepsItsGlobalsAndStoredObjects() throws {
        var quests = try QuestRuntime(store: WorldStateStore(), quests: QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("Counted") + QuestFixture.general(type: 1)
                    + QuestFixture.word("QTGL", 0x0300)
                    + QuestFixture.objective(10, text: "Go") + QuestFixture.marker("ANAM")
                    + QuestFixture.alias(
                        id: 2, name: "Giver", flags: Quest.AliasFlags.storesText.rawValue,
                        fill: QuestFixture.word("ALFR", 0x0500)
                    )
            )
        ))
        quests.globalValue = { _ in 3 }
        quests.aliasBaseObject = { _ in FormID(0x42) }
        try start(told, quests)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.stopQuest(told)
        quests.globalValue = { _ in 4 }
        try start(told, quests)
        let older = try #require(quests.journalRows().last?.older)
        #expect(older.globals == [FormID(0x0300): 3])
        #expect(older.objects == [2: FormID(0x42)])
    }

    /// A direct start and a stage of a stopped quest start a run too.
    @Test func everyKindOfStartKeepsTheOldRun() throws {
        let quests = try runtime()
        try quests.startQuest(told)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.stopQuest(told)
        try quests.startQuest(told)
        #expect(names(quests) == ["Told1"])
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.stopQuest(told)
        try quests.setStage(10, on: told)
        #expect(names(quests) == ["Told2", "Told1"])
        #expect(quests.journalRows().map(\.state.isCompleted) == [true, true])
    }

    @Test func aQuestWithoutTextSharesOneRow() throws {
        let quests = try runtime()
        try start(plain, quests)
        try quests.setObjectiveCompleted(5, true, on: plain)
        try quests.setObjectiveDisplayed(5, true, on: plain)
        try quests.stopQuest(plain)
        try start(plain, quests)
        let rows = quests.journalRows()
        #expect(rows.map(\.run) == [0])
        #expect(rows.first?.older == nil)
    }

    @Test func aFailureReachesTheList() throws {
        let quests = try runtime()
        try start(told, quests)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.setStage(90, on: told)
        #expect(quests.journalRows().first?.state.objective(10).isFailed == true)
        try quests.setObjectiveFailed(10, false, on: told)
        #expect(quests.journalRows().first?.state.objective(10).isFailed == false)
        try quests.failAllObjectives(on: told)
        #expect(quests.journalRows().first?.state.objective(10).isFailed == true)
    }

    @Test func aResetTakesThePresentRunOffThePage() throws {
        let quests = try runtime()
        try start(told, quests)
        try quests.setObjectiveDisplayed(10, true, on: told)
        try quests.resetQuest(told)
        #expect(quests.journalRows().isEmpty)
    }

    /// An older save has no list, so its quests come last.
    @Test func aQuestTheListDoesNotKnowIsStillShown() throws {
        let quests = try runtime()
        quests.store.set(
            QuestRuntimeState(
                isRunning: true, objectives: [QuestObjectiveState(index: 10, isDisplayed: true)]
            ),
            for: Self.key
        )
        try start(plain, quests)
        try quests.setObjectiveDisplayed(5, true, on: plain)
        #expect(names(quests) == ["Plain0", "Told0"])
    }

    @Test func aFullListDropsTheOldestQuest() {
        var ledger = QuestJournalLedger()
        let oldest = ReferenceKey.generated(1)
        let shown = { QuestObjectiveState(index: $0, isDisplayed: true) }
        ledger.record(shown(1), of: oldest, run: 1)
        ledger.record(shown(2), of: oldest, run: 1)
        ledger.keep(QuestJournalRun(quest: oldest, number: 1))
        ledger.keep(QuestJournalRun(quest: oldest, number: 2))
        #expect(ledger.olderRuns.map(\.number) == [1], "a run with nothing to draw is not kept")
        for index in 0 ..< UInt16(QuestJournalLedger.entryLimit - 2) {
            ledger.record(shown(index), of: Self.key, run: 0)
        }
        #expect(ledger.entries.count == QuestJournalLedger.entryLimit)
        ledger.record(QuestObjectiveState(index: 9999), of: Self.key, run: 0)
        #expect(ledger.entries.count == QuestJournalLedger.entryLimit)
        ledger.record(shown(9999), of: Self.key, run: 0)
        #expect(ledger.entries.count == QuestJournalLedger.entryLimit - 1)
        #expect(ledger.olderRun(1, of: oldest) == nil)
    }
}
