// The journal list the quest changes write, and the rows the page reads from it.
// See docs/skyrim/ui/journal.md#what-a-row-shows.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

extension QuestRuntime {
    /// The page's rows, newest first. A quest that the list does not know, as in an older
    /// save, comes last.
    public func journalRows() -> [QuestJournalRow] {
        WorldEffects(owner: self).journalRows()
    }

    /// Flags every shown objective failed, completed ones too.
    @discardableResult
    public func failAllObjectives(on id: FormID) throws -> QuestRuntimeState {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        guard let key = quests.key(for: id) else { throw QuestError.unresolvedQuestKey(id) }
        let before = try state(of: id)
        guard before.takesObjectives else { return before }
        let after = before.failingAllObjectives()
        store.set(after, for: key)
        WorldEffects(owner: self).recordJournal(of: quest, from: before, to: after)
        return after
    }
}

nonisolated extension Quest {
    /// A start makes a new run in the journal only for a quest whose text can differ
    /// between runs.
    var makesJournalRuns: Bool {
        !textDisplayGlobals.isEmpty || aliases.contains { $0.flags.contains(.storesText) }
            || stages.contains { $0.logEntries.contains { $0.text != nil } }
    }

    /// The run of `state` the journal files an objective under.
    func journalRun(of state: QuestRuntimeState) -> UInt32 {
        makesJournalRuns ? state.run : 0
    }
}

extension QuestRuntime.WorldEffects {
    private var ledger: QuestJournalLedger {
        owner.store.component(QuestJournalLedger.self, for: .player) ?? QuestJournalLedger()
    }

    private func update(_ change: (inout QuestJournalLedger) -> Void) {
        let before = ledger
        var after = before
        change(&after)
        if after != before {
            owner.store.set(after, for: .player)
        }
    }

    /// Files the objective a call named, and every other one the call changed.
    func recordJournal(
        of quest: Quest, from before: QuestRuntimeState, to after: QuestRuntimeState,
        naming named: UInt16? = nil
    ) {
        guard let key = owner.quests.key(for: quest.formID) else { return }
        let changed = Set((before.objectives + after.objectives).map(\.index)).filter {
            $0 == named || before.objective($0) != after.objective($0)
        }
        guard !changed.isEmpty else { return }
        let run = quest.journalRun(of: after)
        update { ledger in
            for index in changed.sorted() {
                ledger.record(after.objective(index), of: key, run: run)
            }
        }
    }

    /// Keeps the text data of the present run, before a start replaces it.
    func keepRun(of quest: Quest) {
        guard
            quest.makesJournalRuns, let key = owner.quests.key(for: quest.formID),
            let state = attempt({ try owner.state(of: quest.formID) })
        else { return }
        var run = QuestJournalRun(quest: key, number: state.run)
        run.log = state.journalLog
        for global in owner.textGlobals(of: quest) {
            run.globals[global] = owner.textGlobalValue(global, on: quest.formID)
        }
        for alias in quest.aliases where alias.flags.contains(.storesText) {
            run.objects[alias.id] = owner.storedAliasObject(alias: alias.id, in: quest.formID)
        }
        update { $0.keep(run) }
    }

    func journalRows() -> [QuestJournalRow] {
        let ledger = ledger
        var listed: Set<FormID> = []
        var rows: [QuestJournalRow] = []
        for row in ledger.rows() {
            guard
                let quest = owner.quests.quest(key: row.quest),
                let state = attempt({ try owner.state(of: quest.formID) })
            else { continue }
            if row.run == quest.journalRun(of: state) {
                listed.insert(quest.formID)
                rows.append(QuestJournalRow(
                    quest: quest, state: state.showing(row.objectives), run: row.run
                ))
            } else if let older = ledger.olderRun(row.run, of: row.quest) {
                listed.insert(quest.formID)
                rows.append(QuestJournalRow(
                    quest: quest,
                    state: QuestRuntimeState(
                        isCompleted: true, objectives: row.objectives, journalLog: older.log
                    ),
                    run: row.run, older: older
                ))
            }
        }
        for (quest, state) in owner.runtimeQuests()
            where state.hasShownObjective && !listed.contains(quest.formID)
        {
            rows.append(QuestJournalRow(
                quest: quest, state: state, run: quest.journalRun(of: state)
            ))
        }
        return rows
    }
}
