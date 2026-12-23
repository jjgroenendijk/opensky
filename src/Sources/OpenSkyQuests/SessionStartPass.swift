// The start-game pass: each quest with "Start Game Enabled" and no story manager event
// starts by itself, so its aliases fill and its start-up stage runs. A new game runs it,
// and so does each load. See docs/skyrim/quests/story-manager.md#start-game-pass.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

@MainActor
extension QuestRuntime {
    /// Starts each start-game quest that has no state yet, or whose aliases did not fill
    /// in an earlier pass. A quest whose aliases do not fill is left stopped.
    public func runSessionStart(starter: (any QuestStarting)?) -> SessionStartReport {
        var report = SessionStartReport()
        var state = store.component(StoryManagerState.self, for: .player) ?? StoryManagerState()
        aliasFills.isNewGamePass = !state.isNewGamePassDone
        defer { aliasFills.isNewGamePass = false }
        for id in quests.startGameQuests {
            report.entries.append(sessionStart(id, starter: starter))
        }
        if !state.isNewGamePassDone {
            state = store.component(StoryManagerState.self, for: .player) ?? state
            state.isNewGamePassDone = true
            store.set(state, for: .player)
        }
        return report
    }

    private func sessionStart(_ id: FormID, starter: (any QuestStarting)?) -> SessionStartEntry {
        let entry = { (outcome: SessionStartOutcome) in
            SessionStartEntry(
                quest: id,
                editorID: self.quests.quest(id)?.editorID,
                outcome: outcome
            )
        }
        guard let key = quests.key(for: id) else { return entry(.notInQuestStore) }
        if let saved = store.component(QuestRuntimeState.self, for: key), !saved.isFailedGameStart {
            return entry(.alreadyHasState)
        }
        do {
            if let starter {
                try starter.startQuest(id, event: nil)
            } else {
                try startQuestWithStartUpStage(id, event: nil)
            }
        } catch {
            // Without a stored state the quest would run from its "Start Game Enabled" baseline.
            store.set(QuestRuntimeState(), for: key)
            return entry(.startFailed(String(describing: error)))
        }
        if let started = store.component(QuestRuntimeState.self, for: key) {
            store.set(started.markingRun(), for: key)
        }
        return entry(.started)
    }
}
