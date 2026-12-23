// The pure rules of the journal readouts: which quests the readout lists and how
// it words an objective. Values in, values out. See docs/skyrim/ui/journal.md.

import OpenSkyFormatsESM
public import OpenSkyQuestsInterface

public enum JournalCore {
    /// The readout lists the quests with a shown objective, as the journal does.
    public static func listed(_ entries: [JournalQuestStatus]) -> [JournalQuestStatus] {
        entries.filter { $0.state.hasShownObjective }
    }

    /// Every objective the quest declares, touched or not. An untouched
    /// objective explains a running quest with an empty page.
    static func objectiveLines(_ entry: JournalQuestStatus) -> [String] {
        entry.quest.objectives.map { objective in
            "\(objective.index) \(objectiveWord(entry.state.objective(objective.index)))"
        }
    }

    static func objectiveWord(_ objective: QuestObjectiveState) -> String {
        if objective.isFailed {
            "failed"
        } else if objective.isCompleted {
            "completed"
        } else if objective.isDisplayed {
            "displayed"
        } else {
            "untouched"
        }
    }

    static func declaredStages(of quest: Quest) -> [UInt16] {
        Array(Set(quest.stages.map(\.index))).sorted()
    }
}
