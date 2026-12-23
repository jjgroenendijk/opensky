// The start-game pass over synthetic quests: it starts each "Start Game Enabled" quest with
// no story manager event, leaves a quest stopped when its aliases do not fill, and tries it
// again in the next pass (docs/skyrim/quests/story-manager.md#start-game-pass).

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
@Suite("Start-game pass")
struct SessionStartPassTests {
    private let flagged = FormID(0x0100)
    private let unflagged = FormID(0x0101)
    private let fromEvent = FormID(0x0102)
    private let needsSource = FormID(0x0103)
    private let source = FormID(0x0104)

    /// 0x0100 and 0x0103 start by themselves. 0x0102 also has the flag, but starts from an
    /// event. 0x0103 needs the reference in alias 0 of 0x0104, which runs only once started.
    private func runtime() throws -> QuestRuntime {
        let startsAlone = QuestFixture.general(flags: 0x0001)
        let quests = try QuestFixture.store(
            QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("Flagged") + startsAlone
            )
                + QuestFixture.record(
                    formID: 0x0101,
                    fields: QuestFixture.editorID("Unflagged") + QuestFixture.general()
                )
                + QuestFixture.record(
                    formID: 0x0102,
                    fields: QuestFixture.editorID("FromEvent") + startsAlone
                        + QuestFixture.word("ENAM", FourCC("KILL").rawValue)
                )
                + QuestFixture.record(
                    formID: 0x0103,
                    fields: QuestFixture.editorID("NeedsSource") + startsAlone
                        + QuestFixture.alias(
                            id: 0, name: "Thing",
                            fill: QuestFixture.word("ALEQ", 0x0104) + QuestFixture.word("ALEA", 0)
                        )
                )
                + QuestFixture.record(
                    formID: 0x0104,
                    fields: QuestFixture.editorID("Source") + QuestFixture.general()
                        + QuestFixture.alias(
                            id: 0, name: "Thing", fill: QuestFixture.word("ALFR", 0x0500)
                        )
                )
        )
        return QuestRuntime(store: WorldStateStore(), quests: quests)
    }

    @Test func thePassStartsTheFlaggedQuestsWithoutAnEvent() throws {
        let quests = try runtime()
        let report = quests.runSessionStart(starter: nil)
        #expect(report.entries.map(\.quest) == [flagged, needsSource])
        #expect(report.entries.first?.outcome == .started)
        #expect(try quests.state(of: flagged).isRunning)
        #expect(try quests.state(of: flagged).start.hasRun)
        #expect(try !quests.state(of: unflagged).isRunning)
        #expect(try !quests.state(of: fromEvent).isRunning)
    }

    @Test func aFailedFillLeavesTheQuestStopped() throws {
        let quests = try runtime()
        let report = quests.runSessionStart(starter: nil)
        guard case .startFailed = report.entries.last?.outcome else {
            Issue.record("expected a failed start, got \(String(describing: report.entries.last))")
            return
        }
        #expect(try !quests.state(of: needsSource).isRunning)
    }

    /// A second pass leaves a started quest alone and tries the failed one again.
    @Test func theNextPassTriesAFailedStartAgain() throws {
        let quests = try runtime()
        _ = quests.runSessionStart(starter: nil)
        try quests.startQuest(source)
        let again = quests.runSessionStart(starter: nil)
        #expect(again.entries.map(\.outcome) == [.alreadyHasState, .started])
        #expect(try quests.state(of: needsSource).isRunning)
    }

    /// The first pass of a game leaves its mark in the world state. A save keeps it, so the
    /// quest states play no part in the test for a new game.
    @Test func theFirstPassLeavesItsMark() throws {
        let quests = try runtime()
        #expect(quests.store.component(StoryManagerState.self, for: .player) == nil)
        _ = quests.runSessionStart(starter: nil)
        let state = quests.store.component(StoryManagerState.self, for: .player)
        #expect(state?.isNewGamePassDone == true)
        _ = quests.runSessionStart(starter: nil)
        #expect(quests.store.component(StoryManagerState.self, for: .player) == state)
    }
}
