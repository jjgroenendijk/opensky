// Journal page model: which quests are listed, what a row says, and selection.
// The fixture plugin is not localized, so its text is inline, which also covers
// the unlocalized-mod path through `JournalMenuModel.text`.

import Foundation
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Journal menu model")
struct JournalMenuModelTests {
    private let mainQuest = FormID(0x0100)
    private let sideQuest = FormID(0x0200)
    private let hiddenQuest = FormID(0x0300)

    /// Three quests: a start-game-enabled main quest with two stages and two
    /// objectives, a dormant side quest whose only stage is a start-up stage,
    /// and one of DNAM type 0.
    private func store() throws -> QuestStore {
        try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("MQ101")
                    + QuestFixture.full("Unbound")
                    + QuestFixture.general(flags: 0x0001, type: 1)
                    + QuestFixture.stage(10)
                    + QuestFixture.logEntry(text: "A dragon attacked Helgen.")
                    + QuestFixture.stage(20)
                    + QuestFixture.logEntry(text: "I escaped through the keep.")
                    + QuestFixture.objective(10, text: "Escape Helgen")
                    + QuestFixture.objective(20, text: "Follow Hadvar")
            )
                + QuestFixture.record(
                    formID: 0x0200,
                    fields: QuestFixture.editorID("FreeformRiften")
                        + QuestFixture.full("Supply and Demand")
                        + QuestFixture.general(type: 8)
                        + QuestFixture.stage(5, flags: 0x02)
                        + QuestFixture.logEntry(text: "Someone wants a delivery.")
                        + QuestFixture.objective(5, text: "Deliver the parcel")
                )
                + QuestFixture.record(
                    formID: 0x0300,
                    fields: QuestFixture.editorID("HiddenController")
                        + QuestFixture.general(flags: 0x0001, type: 0)
                        + QuestFixture.stage(1)
                        + QuestFixture.logEntry(text: "No type")
                        + QuestFixture.objective(1, text: "Clear the barrow")
                )
        )
    }

    /// The main quest shows its first objective, so it is on the page; a running
    /// quest with nothing to show is not.
    private func runtime(showingMainQuest: Bool = true) throws -> QuestRuntime {
        let runtime = try QuestRuntime(store: WorldStateStore(), quests: store())
        if showingMainQuest {
            try runtime.setObjectiveDisplayed(10, on: mainQuest)
        }
        return runtime
    }

    private func startSideQuest(_ runtime: QuestRuntime) throws {
        try runtime.startQuest(sideQuest)
        try runtime.setObjectiveDisplayed(5, on: sideQuest)
    }

    private func model(_ runtime: QuestRuntime) -> JournalMenuModel {
        JournalMenuModel.build(runtime: runtime, strings: nil)
    }

    // MARK: - Row set

    /// A shown objective decides the list, for a quest of type 0 too.
    @Test
    func listsQuestsWithAShownObjectiveOfAnyType() throws {
        let runtime = try runtime()
        let built = model(runtime)
        #expect(built.active.map(\.editorID) == ["MQ101"])
        #expect(built.completed.isEmpty)
        // The hidden quest is start-game-enabled, so it *is* running.
        #expect(try runtime.state(of: hiddenQuest).isRunning)
        try runtime.setObjectiveDisplayed(1, on: hiddenQuest)
        #expect(Set(model(runtime).active.map(\.editorID)) == ["MQ101", "HiddenController"])
        try runtime.stopQuest(hiddenQuest)
        #expect(model(runtime).active.contains { $0.editorID == "HiddenController" })
    }

    @Test
    func startingAQuestPutsItOnThePage() throws {
        let runtime = try runtime()
        try startSideQuest(runtime)
        #expect(model(runtime).active.map(\.editorID) == ["FreeformRiften", "MQ101"])
    }

    /// Completing does not stop a quest, but the page lists it as completed only.
    @Test
    func aCompletedRunningQuestIsListedAsCompleted() throws {
        let runtime = try runtime()
        try runtime.completeQuest(mainQuest)
        let built = model(runtime)
        #expect(built.active.isEmpty)
        #expect(built.completed.map(\.editorID) == ["MQ101"])
        #expect(built.completed.first?.isCompleted == true)
    }

    // MARK: - Row content

    @Test
    func aRowCarriesTheResolvedTitleTypeAndHighestStage() throws {
        let runtime = try runtime()
        try runtime.setStage(20, on: mainQuest)
        try runtime.setStage(10, on: mainQuest)
        let row = try #require(model(runtime).active.first)
        #expect(row.title == "Unbound")
        #expect(row.editorID == "MQ101")
        #expect(row.kind == .mainQuest)
        // Setting a lower stage afterwards never lowers the current stage.
        #expect(row.stage == 20)
    }

    /// A quest with no FULL falls back to its editor ID: a row with no label
    /// would be unselectable.
    @Test
    func aQuestWithoutANameFallsBackToItsEditorID() throws {
        let store = try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("NamelessQuest")
                    + QuestFixture.general(flags: 0x0001, type: 1)
                    + QuestFixture.stage(10)
                    + QuestFixture.objective(10, text: "Do something")
            )
        )
        let runtime = QuestRuntime(store: WorldStateStore(), quests: store)
        try runtime.setObjectiveDisplayed(10, on: FormID(0x0100))
        #expect(model(runtime).active.first?.title == "NamelessQuest")
    }

    /// A running quest with no displayed objective is a background quest, such as one that tracks
    /// an achievement.
    @Test
    func aRunningQuestWithNothingToShowIsNotListed() throws {
        let store = try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100,
                fields: QuestFixture.editorID("BYOHHouseBuilding")
                    + QuestFixture.general(flags: 0x0001, type: 6)
                    + QuestFixture.stage(10)
                    + QuestFixture.objective(10, text: "Build a house")
            )
        )
        let runtime = QuestRuntime(store: WorldStateStore(), quests: store)
        #expect(try runtime.state(of: FormID(0x0100)).isRunning)
        #expect(model(runtime).active.isEmpty)
    }

    /// The page shows the newest log entry only, the one the last set stage wrote.
    @Test
    func theJournalShowsTheNewestLogEntry() throws {
        let runtime = try runtime()
        try runtime.setStage(20, on: mainQuest)
        let partial = try #require(model(runtime).active.first)
        #expect(partial.logEntries == ["I escaped through the keep."])

        try runtime.setStage(10, on: mainQuest)
        let newest = try #require(model(runtime).active.first)
        #expect(newest.logEntries == ["A dragon attacked Helgen."])
        #expect(newest.descriptionText == "A dragon attacked Helgen.")
    }

    /// A Fail Quest stage item moves the quest to the finished list, marked failed.
    @Test
    func aFailedQuestIsListedAsFailed() throws {
        let store = try QuestFixture.store(QuestFixture.record(
            formID: 0x0100,
            fields: QuestFixture.editorID("Doomed") + QuestFixture.general(flags: 0x0001, type: 1)
                + QuestFixture.stage(10) + QuestFixture.logEntry(text: "It began.")
                + QuestFixture.stage(90) + QuestFixture.logEntry(flags: 0x02, text: "It failed.")
                + QuestFixture.objective(10, text: "Survive")
        ))
        let runtime = QuestRuntime(store: WorldStateStore(), quests: store)
        try runtime.setObjectiveDisplayed(10, on: FormID(0x0100))
        try runtime.setStage(90, on: FormID(0x0100))
        let page = model(runtime)
        #expect(page.active.isEmpty)
        let failed = try #require(page.completed.first)
        #expect(failed.isFailed)
        #expect(failed.logEntries == ["It failed."])
    }

    /// An untouched objective is not on the page; the three display flags map
    /// onto the three states, failed winning over completed.
    @Test
    func onlyTouchedObjectivesAppearAndFailedWins() throws {
        let runtime = try runtime(showingMainQuest: false)
        #expect(model(runtime).active.isEmpty)

        try runtime.setObjectiveDisplayed(10, on: mainQuest)
        try runtime.setObjectiveCompleted(20, on: mainQuest)
        #expect(model(runtime).active.first?.objectives.map(\.index) == [10])
        try runtime.setObjectiveDisplayed(20, on: mainQuest)
        let shown = try #require(model(runtime).active.first)
        #expect(shown.objectives.map(\.index) == [10, 20])
        #expect(shown.objectives.map(\.text) == ["Escape Helgen", "Follow Hadvar"])
        #expect(shown.objectives.map(\.state) == [.displayed, .completed])

        try runtime.setObjectiveFailed(20, on: mainQuest)
        let failed = try #require(model(runtime).active.first)
        #expect(failed.objectives.last?.state == .failed)
    }

    // MARK: - Selection

    @Test
    func selectionClampsAndNeverWraps() throws {
        let runtime = try runtime()
        try startSideQuest(runtime)
        var built = model(runtime)
        #expect(built.selectedIndex == 0)

        built.moveSelection(by: -1)
        #expect(built.selectedIndex == 0)
        built.moveSelection(by: 1)
        #expect(built.selectedIndex == 1)
        built.moveSelection(by: 1)
        #expect(built.selectedIndex == 1)
        #expect(built.selectedEntry?.editorID == "MQ101")
    }

    /// An empty list holds the movie's own nothing-selected sentinel.
    @Test
    func anEmptyListSelectsNothing() throws {
        let built = try model(runtime(showingMainQuest: false))
        #expect(built.isEmpty)
        #expect(built.selectedIndex == -1)
        #expect(built.selectedEntry == nil)
    }

    /// A finished quest that still runs is listed once, below the running ones.
    @Test
    func finishedQuestsFollowTheRunningOnes() throws {
        let runtime = try runtime()
        try startSideQuest(runtime)
        try runtime.completeQuest(sideQuest)
        var built = model(runtime)
        #expect(built.entries.map(\.editorID) == ["MQ101", "FreeformRiften"])
        built.select(built.entries[1].id)
        #expect(built.selectedEntry?.editorID == "FreeformRiften")
    }

    /// A second run is a row of its own, and the first one reads as completed.
    @Test
    func eachRunOfAQuestIsItsOwnRow() throws {
        let runtime = try runtime()
        try startSideQuest(runtime)
        try runtime.stopQuest(sideQuest)
        try startSideQuest(runtime)
        let built = JournalMenuModel.build(runtime: runtime, strings: nil, olderAliases: { run in
            #expect(run.number == 1)
            return .none
        })
        #expect(built.active.map(\.id) == [
            JournalRowID(quest: sideQuest, run: 2), JournalRowID(quest: mainQuest, run: 0)
        ])
        #expect(built.completed.map(\.id) == [JournalRowID(quest: sideQuest, run: 1)])
        #expect(built.completed.first?.isTracked == false)
        #expect(built.completed.first?.objectives.map(\.text) == ["Deliver the parcel"])
    }
}
