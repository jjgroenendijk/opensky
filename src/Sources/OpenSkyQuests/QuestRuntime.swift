// Quest accounting: start, stop, complete and advance quests through
// `WorldStateStore.set(_:for:in:)`, so each write reaches the journal and the
// save. A quest has no cell, so its writes never trigger a cell rebuild.
// Each impossible request throws a `QuestError` and writes nothing, because a
// silent no-op would hide a caller bug. See docs/skyrim/quests/state.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
public import OpenSkyWorldState

/// Reads and mutates quest state on top of a `WorldStateStore`.
@MainActor
public struct QuestRuntime: QuestAccess {
    public let store: WorldStateStore
    /// Plugin-side index every mutation validates against and takes its
    /// session-stable keys from.
    public let quests: QuestStore
    public let locations: LocationStore?
    /// The loaded world for the Find Matching Reference fills. Nil skips them.
    public var referenceSearch: (@MainActor () -> QuestReferenceSearch?)?
    /// Places a new reference of a base at an anchor, for "Create Reference to Object".
    /// Nil leaves those aliases empty.
    public var referenceCreator: (@MainActor (QuestAliasCreation) -> ReferenceKey?)?
    /// Gives and takes the factions, spells, and items of the aliases a reference
    /// enters and leaves. Nil gives nothing.
    public var aliasDataChanged: (@MainActor ([QuestAliasDataChange]) -> Void)?
    /// The current value of a global. Nil gives a starting quest no copies.
    public var globalValue: (@MainActor (FormID) -> Float?)?
    /// The value the plugins give a global, which a quest that runs from the start of the
    /// game copied. Nil shows such a quest the current value.
    public var authoredGlobalValue: (@MainActor (FormID) -> Float?)?
    /// The base object of a reference, a leveled actor resolved to its real base. Nil
    /// stores no alias text.
    public var aliasBaseObject: (@MainActor (ReferenceKey) -> FormID?)?
    /// The load-order FormID of the location a "stores text" alias stores.
    public var aliasLocationObject: (@MainActor (ResolvedFormID) -> FormID?)?
    /// Copies of this runtime share it, so a run fills once whichever copy asks.
    let aliasFills = QuestAliasFillMemo()

    public init(store: WorldStateStore, quests: QuestStore, locations: LocationStore? = nil) {
        self.store = store
        self.quests = quests
        self.locations = locations
    }

    // MARK: - Reading

    /// The quest's effective state: its runtime component when it has one, its
    /// re-derived plugin baseline when it does not.
    ///
    /// - Throws: `QuestError.unknownQuest` when no loaded plugin defines it,
    ///   `QuestError.unresolvedQuestKey` when its FormID does not resolve.
    public func state(of id: FormID) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        return state(of: resolved)
    }

    /// Whether the quest has been touched at runtime, as opposed to still
    /// reading straight from plugin data.
    func hasRuntimeState(_ id: FormID) -> Bool {
        guard let key = quests.key(for: id) else { return false }
        return store.component(QuestRuntimeState.self, for: key) != nil
    }

    /// Convenience for a caller holding an editor ID rather than a FormID,
    /// which is what a console line and an agent command carry.
    public func state(editorID: String) throws -> QuestRuntimeState {
        guard let quest = quests.quest(editorID: editorID) else {
            throw QuestError.unknownQuest(FormID(0))
        }
        return try state(of: quest.formID)
    }

    /// Every quest with runtime state, in `ReferenceKey` order, with its record.
    public func runtimeQuests() -> [(quest: Quest, state: QuestRuntimeState)] {
        store.derived([(quest: Quest, state: QuestRuntimeState)].self, from: quests) {
            // A plain loop: a closure in main-actor code pays an executor check per call.
            var found: [(quest: Quest, state: QuestRuntimeState)] = []
            for quest in quests.sortedQuests() {
                if
                    let key = quests.key(for: quest.formID),
                    let state = store.component(QuestRuntimeState.self, for: key)
                {
                    found.append((quest: quest, state: state))
                }
            }
            return found
        }
    }

    /// Every quest whose effective state is running, with its key, in editor-ID
    /// order. These are the quests the Papyrus side builds scripts for.
    public func runningQuests() -> [(quest: Quest, key: ReferenceKey)] {
        store.derived([(quest: Quest, key: ReferenceKey)].self, from: quests) {
            var running: [(quest: Quest, key: ReferenceKey)] = []
            for quest in quests.sortedQuests() {
                guard let key = quests.key(for: quest.formID) else { continue }
                let state = store.component(QuestRuntimeState.self, for: key)
                    ?? QuestRuntimeState.baseline(for: quest)
                if state.isRunning {
                    running.append((quest: quest, key: key))
                }
            }
            return running
        }
    }

    /// The seam condition functions read quest state through: this session's
    /// runtime states over the plugin baselines.
    public func resolution() -> QuestResolution {
        store.derived(QuestResolution.self, from: quests) {
            var overrides: [ReferenceKey: QuestRuntimeState] = [:]
            for key in quests.sortedKeys {
                if let state = store.component(QuestRuntimeState.self, for: key) {
                    overrides[key] = state
                }
            }
            return QuestResolution(defaults: quests, overrides: overrides)
        }
    }

    // MARK: - Running state

    /// Starts the quest, filling its aliases first. A non-optional alias that
    /// stays empty throws `QuestError.aliasFillFailed` and writes nothing.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func startQuest(_ id: FormID) throws -> QuestRuntimeState {
        try startQuest(id, event: nil)
    }

    /// - Parameter event: the story-manager event that starts it, for event aliases.
    @discardableResult
    public func startQuest(_ id: FormID, event: StoryEventData?) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        // A direct start does not wait for a stop, so the shut-down stages never run.
        if state(of: resolved).awaitsStop {
            try stopQuest(id)
        }
        if !state(of: resolved).isRunning {
            WorldEffects(owner: self).keepRun(of: resolved.quest)
        }
        try fillAliases(of: resolved.quest, key: resolved.key, event: event)
        let quest = resolved.quest
        return try apply(to: id) { $0.isRunning ? $0 : startingRun($0.starting(), quest) }
    }

    /// Starts the quest and sets its start-up stages, as the game does on a real start.
    @discardableResult
    func startQuestWithStartUpStage(
        _ id: FormID,
        event: StoryEventData?
    ) throws -> QuestRuntimeState {
        var state = try startQuest(id, event: event)
        for stage in quests.quest(id)?.startUpStages ?? [] {
            state = try setStage(stage, on: id)
        }
        return state
    }

    /// Stops the quest at once, without its shut-down stages. A session with scripts takes
    /// the steps `requestStop`, `beginShutDown`, and `finishStop`. Reached stages and the
    /// completed flag stay; the alias table goes.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func stopQuest(_ id: FormID) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        clearAliases(key: resolved.key)
        return try apply(to: id) { endingRun($0.stopping(), of: resolved.quest) }
    }

    /// Flags the quest completed and leaves it running, as `CompleteQuest()` does
    /// (<https://ck.uesp.net/wiki/CompleteQuest_-_Quest>).
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func completeQuest(_ id: FormID) throws -> QuestRuntimeState {
        let wasCompleted = try state(of: id).isCompleted
        let state = try apply(to: id, requiringRunning: true) { $0.completing() }
        if !wasCompleted, let quest = quests.quest(id) {
            countCompletion(of: quest)
        }
        return state
    }

    // MARK: - Stages

    /// Records `index` as reached and, the first time, applies the stage `items` that
    /// passed: the newest log entry, Complete Quest, and Fail Quest. Nil `items` takes
    /// `defaultItems`. A stopped quest starts, filling its aliases
    /// (<https://ck.uesp.net/wiki/Quest_Stages_Tab>). No stage stops the quest.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func setStage(
        _ index: UInt16, on id: FormID, items: [Int]? = nil
    ) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        let matching = resolved.quest.stages.filter { $0.index == index }
        guard let stage = matching.first else {
            throw QuestError.unknownStage(quest: id, stage: index)
        }
        let before = state(of: resolved)
        var state = before
        if !state.isBusy {
            WorldEffects(owner: self).keepRun(of: resolved.quest)
            try fillAliases(of: resolved.quest, key: resolved.key)
            state = startingRun(state.starting(), resolved.quest)
        }
        state = state.reachingStage(index)
        let applies = !before.isStageDone(index) || resolved.quest.allowsRepeatedStages
        if applies {
            state = state.applying(items ?? stage.defaultItems, of: stage)
        }
        store.set(state, for: resolved.key)
        if applies {
            WorldEffects(owner: self).recordJournal(of: resolved.quest, from: before, to: state)
            queueNextQuests(of: stage, items: items ?? stage.defaultItems, in: resolved.quest)
        }
        if state.isCompleted, !before.isCompleted {
            countCompletion(of: resolved.quest)
        }
        return state
    }

    // MARK: - Objectives

    /// Shows or hides one objective in the journal. No objective call starts a quest: on
    /// a stopped quest it changes nothing.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func setObjectiveDisplayed(
        _ index: UInt16,
        _ isDisplayed: Bool = true,
        on id: FormID
    ) throws -> QuestRuntimeState {
        let state = try applyToObjective(index, on: id) {
            $0.isCompleted ? $0 : $0.settingObjectiveDisplayed(index, isDisplayed)
        }
        if isDisplayed, state.objective(index).isDisplayed {
            trackIfNothingIsTracked(id)
        }
        return state
    }

    /// Flags one objective completed, or clears that flag.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func setObjectiveCompleted(
        _ index: UInt16,
        _ isCompleted: Bool = true,
        on id: FormID
    ) throws -> QuestRuntimeState {
        let wasCompleted = try state(of: id).objective(index).isCompleted
        let state = try applyToObjective(index, on: id) {
            $0.settingObjectiveCompleted(index, isCompleted)
        }
        let completes = !wasCompleted && state.objective(index).isCompleted
        if completes, quests.quest(id)?.kind == .miscellaneous {
            store.incrementMiscStat("Misc Objectives Completed")
        }
        return state
    }

    /// Flags one objective failed, or clears that flag.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    public func setObjectiveFailed(
        _ index: UInt16,
        _ isFailed: Bool = true,
        on id: FormID
    ) throws -> QuestRuntimeState {
        try applyToObjective(index, on: id) {
            $0.isCompleted ? $0 : $0.settingObjectiveFailed(index, isFailed)
        }
    }

    // MARK: - Reset

    /// Drops the quest's runtime state and alias table, so it re-derives from
    /// plugin data. Returns true when state was removed.
    @discardableResult
    func reset(_ id: FormID) -> Bool {
        guard let key = quests.key(for: id) else { return false }
        let clearedAliases = clearAliases(key: key)
        return store.reset(.quest, for: key) || clearedAliases
    }

    // MARK: - Private

    /// `UpdateCurrentInstanceGlobal`: refreshes the quest's copy and returns true. A
    /// global on the text list with no copy yet gets one, and the result is false. A
    /// global that is not on the list changes nothing.
    public func updateInstanceGlobal(_ global: FormID, on id: FormID) throws -> Bool {
        let resolved = try resolve(id)
        let current = state(of: resolved)
        guard
            textGlobals(of: resolved.quest).contains(global),
            let value = globalValue?(global)
        else { return false }
        let hadCopy = instanceGlobal(global, of: resolved.quest, in: current) != nil
        store.set(current.settingInstanceGlobal(global, to: value), for: resolved.key)
        return hadCopy
    }

    /// One quest resolved to everything a mutation needs: the record it
    /// validates against and the key its state is filed under.
    private struct ResolvedQuest {
        let quest: Quest
        let key: ReferenceKey
    }

    private func resolve(_ id: FormID) throws -> ResolvedQuest {
        guard let quest = quests.quest(id) else {
            throw QuestError.unknownQuest(id)
        }
        guard let key = quests.key(for: id) else {
            throw QuestError.unresolvedQuestKey(id)
        }
        return ResolvedQuest(quest: quest, key: key)
    }

    private func state(of resolved: ResolvedQuest) -> QuestRuntimeState {
        store.component(QuestRuntimeState.self, for: resolved.key)
            ?? QuestRuntimeState.baseline(for: resolved.quest)
    }

    /// Resolves, optionally insists the quest is running, applies `change` to
    /// the effective state and writes the result.
    private func apply(
        to id: FormID,
        requiringRunning: Bool = false,
        _ change: (QuestRuntimeState) -> QuestRuntimeState
    ) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        let current = state(of: resolved)
        guard !requiringRunning || current.isRunning else {
            throw QuestError.questNotRunning(id)
        }
        let updated = change(current)
        store.set(updated, for: resolved.key)
        return updated
    }

    /// The three objective mutations differ only in which flag they set, so
    /// they share the index check and the rule for a stopped quest here.
    private func applyToObjective(
        _ index: UInt16,
        on id: FormID,
        _ change: (QuestRuntimeState) -> QuestRuntimeState
    ) throws -> QuestRuntimeState {
        let resolved = try resolve(id)
        guard resolved.quest.objectives.contains(where: { $0.index == index }) else {
            throw QuestError.unknownObjective(quest: id, objective: index)
        }
        let state = state(of: resolved)
        guard state.takesObjectives else { return state }
        let after = try apply(to: id, change)
        WorldEffects(owner: self)
            .recordJournal(of: resolved.quest, from: state, to: after, naming: index)
        return after
    }
}
