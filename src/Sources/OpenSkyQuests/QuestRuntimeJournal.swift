// What the journal adds to quest state: which quests the player tracks, and the
// misc stats a completion counts. See docs/engine/journal.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

extension QuestRuntime {
    public func isTracked(_ id: FormID) -> Bool {
        guard let key = quests.key(for: id) else { return false }
        return store.component(QuestTrackingState.self, for: key)?.isTracked ?? false
    }

    /// Tracked quests that run, in editor-ID order.
    public func trackedQuests() -> [Quest] {
        runningQuests().compactMap { entry in
            store.component(QuestTrackingState.self, for: entry.key)?.isTracked == true
                ? entry.quest : nil
        }
    }

    public func setTracked(_ id: FormID, _ isTracked: Bool) {
        guard let key = quests.key(for: id) else { return }
        store.set(QuestTrackingState(isTracked: isTracked), for: key)
    }

    /// A journal quest is tracked when it first shows an objective, as a new quest
    /// is in the game. An untracked quest stays untracked.
    func trackOnFirstObjective(_ id: FormID) {
        guard
            let quest = quests.quest(id), quest.kind != .none,
            let key = quests.key(for: id),
            store.component(QuestTrackingState.self, for: key) == nil
        else { return }
        store.set(QuestTrackingState(isTracked: true), for: key)
    }

    /// A journal quest counts once, under "Quests Completed" and its type's stat.
    func countCompletion(of quest: Quest) {
        guard quest.kind != .none else { return }
        store.incrementMiscStat(MiscStats.questsCompleted)
        if let name = MiscStats.completionStat(for: quest.kind) {
            store.incrementMiscStat(name)
        }
    }
}

nonisolated extension MiscStats {
    /// The per-type stat a completion counts. Misc quests count their objectives.
    static func completionStat(for kind: Quest.Kind) -> String? {
        switch kind {
        case .mainQuest: "Main Quests Completed"
        case .sideQuests: "Side Quests Completed"
        case .companionQuests: "The Companions Quests Completed"
        case .magesGuild: "College of Winterhold Quests Completed"
        case .thievesGuild: "Thieves' Guild Quests Completed"
        case .darkBrotherhood: "The Dark Brotherhood Quests Completed"
        case .civilWar: "Civil War Quests Completed"
        case .daedricQuests: "Daedric Quests Completed"
        case .vampire: "Dawnguard Quests Completed"
        case .dragonborn: "Dragonborn Quests Completed"
        case .none, .miscellaneous, .unknown: nil
        }
    }
}

extension QuestRuntime {
    /// The quest's `QTGL` globals as load-order FormIDs.
    func textGlobals(of quest: Quest) -> [FormID] {
        let translation = quests.translation(of: quest.formID)
        return quest.textDisplayGlobals.map { translation?($0) ?? $0 }
    }

    /// A starting quest copies the value of each global on its text list. Its journal
    /// text shows the copies, so a later change of a global does not change the text.
    func takingGlobalCopies(_ state: QuestRuntimeState, _ quest: Quest) -> QuestRuntimeState {
        guard let globalValue else { return state }
        var values: [FormID: Float] = [:]
        for global in textGlobals(of: quest) {
            values[global] = globalValue(global)
        }
        return state.copyingGlobals(values)
    }

    /// What a `<Global=...>` tag of the quest shows for `global`: the quest's copy, or
    /// the current value when it started with none. Nil for a global off its text list.
    public func textGlobalValue(_ global: FormID, on id: FormID) -> Float? {
        guard let quest = quests.quest(id), textGlobals(of: quest).contains(global) else {
            return nil
        }
        return attempt { try state(of: id) }?.instanceGlobals[global] ?? globalValue?(global)
    }

    /// A journal entry that completes its quest queues the start of its next quest,
    /// unless that quest runs (docs/engine/quest-flags.md#next-quest).
    func queueNextQuests(of stage: Quest.Stage, items: [Int], in quest: Quest) {
        let translation = quests.translation(of: quest.formID)
        for item in items where stage.logEntries.indices.contains(item) {
            let entry = stage.logEntries[item]
            guard
                entry.text != nil, entry.flags.contains(.completeQuest),
                let next = entry.nextQuest.map({ translation?($0) ?? $0 }),
                let target = quests.quest(next), let state = attempt({ try self.state(of: next) }),
                !state.isRunning, !state.awaitsStart,
                !(target.runsOnce && state.start.hasRun)
            else { continue }
            _ = attempt { try queueStart(next, stage: nil, objective: nil) }
        }
    }
}
