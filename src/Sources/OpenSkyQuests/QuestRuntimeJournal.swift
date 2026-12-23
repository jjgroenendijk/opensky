// What the journal adds to quest state: which quests the player tracks, and the
// misc stats a completion counts. See docs/skyrim/ui/journal.md.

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

    /// Kept as the tracking state of the player's key, so the save keeps it with the
    /// quests' own tracking. A save without it reads as on.
    public var showsMiscObjectives: Bool {
        store.component(QuestTrackingState.self, for: .player)?.isTracked ?? true
    }

    public func setShowsMiscObjectives(_ shows: Bool) {
        store.set(QuestTrackingState(isTracked: shows), for: .player)
    }

    /// The game tracks a journal quest by itself only when nothing counts as tracked
    /// (docs/skyrim/quests/tracking.md#tracking-a-new-quest). A non-misc quest is checked
    /// once, at its first shown objective; a misc quest at each one, and tracking it
    /// turns the misc switch on.
    func trackIfNothingIsTracked(_ id: FormID) {
        guard let quest = quests.quest(id), quest.kind != .none, let key = quests.key(for: id)
        else { return }
        let own = store.component(QuestTrackingState.self, for: key)
        let isMisc = quest.kind == .miscellaneous
        guard isMisc ? own?.isTracked != true : own == nil else { return }
        let tracks = !anythingCountsAsTracked()
        store.set(QuestTrackingState(isTracked: tracks), for: key)
        if tracks, isMisc {
            setShowsMiscObjectives(true)
        }
    }

    /// A listed objective of a tracked non-misc quest counts; one of a tracked misc
    /// quest counts while it is open and the misc switch is on.
    func anythingCountsAsTracked() -> Bool {
        let showsMisc = showsMiscObjectives
        for (quest, state) in runtimeQuests() where quest.kind != .none && isTracked(quest.formID) {
            let isMisc = quest.kind == .miscellaneous
            guard !isMisc || showsMisc else { continue }
            let counts = state.objectives.contains { objective in
                objective.isDisplayed && (!isMisc || !objective.isCompleted && !objective.isFailed)
            }
            if counts {
                return true
            }
        }
        return false
    }

    /// A reset of a completed quest takes its completion back, except for a misc quest.
    func uncountCompletion(of quest: Quest) {
        guard quest.kind != .none, quest.kind != .miscellaneous else { return }
        store.incrementMiscStat(MiscStats.questsCompleted, by: -1)
        if let name = MiscStats.completionStat(for: quest.kind) {
            store.incrementMiscStat(name, by: -1)
        }
    }

    /// A quest counts once, under "Quests Completed" and its type's stat. A misc quest
    /// counts only its objectives.
    func countCompletion(of quest: Quest) {
        guard quest.kind != .none, quest.kind != .miscellaneous else { return }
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
        case .companionQuests: "The Companions Quests Completed"
        case .magesGuild: "College of Winterhold Quests Completed"
        case .thievesGuild: "Thieves' Guild Quests Completed"
        case .darkBrotherhood: "The Dark Brotherhood Quests Completed"
        case .civilWar: "Civil War Quests Completed"
        case .daedricQuests: "Daedric Quests Completed"
        case .vampire: "Dawnguard Quests Completed"
        case .dragonborn: "Dragonborn Quests Completed"
        // Only a script raises "Side Quests Completed".
        case .sideQuests, .none, .miscellaneous, .unknown: nil
        }
    }
}

extension QuestRuntime {
    /// The quest's `QTGL` globals as load-order FormIDs.
    func textGlobals(of quest: Quest) -> [FormID] {
        let translation = quests.translation(of: quest.formID)
        return quest.textDisplayGlobals.map { translation?($0) ?? $0 }
    }

    /// A start makes a new run. It copies the value of each global on the text list, so a
    /// later change of a global does not change the text, and stores the alias objects.
    func startingRun(_ state: QuestRuntimeState, _ quest: Quest) -> QuestRuntimeState {
        var values: [FormID: Float] = [:]
        if let globalValue {
            for global in textGlobals(of: quest) {
                values[global] = globalValue(global)
            }
        }
        let table = quests.key(for: quest.formID)
            .flatMap { store.component(QuestAliasState.self, for: $0) } ?? .empty
        var objects: [UInt32: FormID] = [:]
        for alias in quest.aliases where alias.flags.contains(.storesText) {
            objects[alias.id] = storedObject(of: table.reference(forAlias: alias.id))
                ?? table.location(forAlias: alias.id).flatMap { aliasLocationObject?($0) }
        }
        let run = state.run &+ 1
        renameAliases(of: quest, old: .empty, new: table, run: run)
        return state.copyingGlobals(values).storingAliasObjects(objects).inRun(run)
    }

    /// A "stores text" alias that fills while the quest runs stores its new object.
    func storeAliasText(_ aliasID: UInt32, _ object: FormID?, on id: FormID) {
        guard
            let quest = quests.quest(id),
            quest.alias(id: aliasID)?.flags.contains(.storesText) == true,
            let key = quests.key(for: id),
            let state = store.component(QuestRuntimeState.self, for: key), state.isRunning,
            let object
        else { return }
        var objects = state.storedAliasObjects
        objects[aliasID] = object
        store.set(state.storingAliasObjects(objects), for: key)
    }

    func storedObject(of reference: ReferenceKey?) -> FormID? {
        reference.flatMap { aliasBaseObject?($0) }
    }

    /// The object a "stores text" alias of the quest stored in this run. A quest with no
    /// run yet, such as one of an older save, reads the present fill.
    public func storedAliasObject(alias aliasID: UInt32, in id: FormID) -> FormID? {
        guard let state = attempt({ try state(of: id) }) else { return nil }
        if let stored = state.storedAliasObjects[aliasID] {
            return stored
        }
        guard
            state.run == 0, let key = quests.key(for: id),
            quests.quest(id)?.alias(id: aliasID)?.flags.contains(.storesText) == true
        else { return nil }
        return storedObject(
            of: store.component(QuestAliasState.self, for: key)?.reference(forAlias: aliasID)
        )
    }

    /// The stop deletes the run's instance data, unless a reached stage has flag `0x08` or
    /// an objective is still displayed (docs/skyrim/quests/flags.md#stage-flags).
    func endingRun(_ state: QuestRuntimeState, of quest: Quest) -> QuestRuntimeState {
        let kept = quest.stages.contains { stage in
            stage.flags.contains(.keepsInstanceData) && state.isStageDone(stage.index)
        }
        return kept || state.objectives.contains(where: \.isDisplayed)
            ? state : state.droppingInstanceData()
    }

    /// What a `<Global=...>` tag of the quest shows for `global`: the quest's copy, or
    /// the current value when it started with none. Nil for a global off its text list.
    public func textGlobalValue(_ global: FormID, on id: FormID) -> Float? {
        guard let quest = quests.quest(id), textGlobals(of: quest).contains(global) else {
            return nil
        }
        return attempt { try state(of: id) }.flatMap { instanceGlobal(global, of: quest, in: $0) }
            ?? globalValue?(global)
    }

    /// The run's copy of a text global. A quest that runs from the start of the game made
    /// its copies before any script ran, so they are the plugins' values.
    func instanceGlobal(
        _ global: FormID, of quest: Quest, in state: QuestRuntimeState
    ) -> Float? {
        if let copy = state.instanceGlobals[global] {
            return copy
        }
        guard state.run == 0, state.isRunning, quest.flags.contains(.startGameEnabled) else {
            return nil
        }
        return authoredGlobalValue?(global)
    }

    /// A journal entry that completes its quest queues the start of its next quest,
    /// unless that quest runs (docs/skyrim/quests/flags.md#next-quest).
    func queueNextQuests(of stage: Quest.Stage, items: [Int], in quest: Quest) {
        WorldEffects(owner: self).queueNextQuests(of: stage, items: items, in: quest)
    }
}
