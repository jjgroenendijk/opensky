// The session's `PapyrusWorldQuestBridge`. Every change goes through
// `QuestRuntime`. This file adds the script side: start makes scripts, stop
// retires them, and a stage change queues its fragments. Unlike the game,
// `SetStage` and `Start` do not wait (docs/skyrim/scripting/papyrus-quests.md).

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
extension PapyrusWorldStateBridge.QuestScripts {
    func isQuestRunning(_ key: ReferenceKey) -> Bool {
        guard let resolved = attempt({ try resolveQuest(key) }) else { return false }
        let state = attempt { try resolved.runtime.state(of: resolved.quest.formID) }
        return state?.isRunning ?? false
    }

    public func questState(for key: ReferenceKey) throws -> QuestRuntimeState {
        let resolved = try resolveQuest(key)
        return try resolved.runtime.state(of: resolved.quest.formID)
    }

    /// Starts the quest, instantiates its scripts, and sets its start-up stage, so
    /// `Start()` returns with the quest at that stage
    /// (<https://ck.uesp.net/wiki/Start_-_Quest>). A running quest keeps its instances.
    @discardableResult
    func startQuest(for key: ReferenceKey) throws -> Bool {
        let resolved = try resolveQuest(key)
        let wasRunning = try resolved.runtime.state(of: resolved.quest.formID).isRunning
        let state = try resolved.runtime.startQuest(resolved.quest.formID)
        if !wasRunning {
            bridge.world?.questRuns.retireStoppedNow(key)
        }
        attachQuestScripts(resolved.quest, key: key)
        guard !wasRunning else { return state.isRunning }
        if let startUp = resolved.quest.stages.first(where: { $0.flags.contains(.startUpStage) }) {
            try setQuestStage(startUp.index, for: key)
        }
        bridge.natives.story.questStarted?(resolved.quest.formID)
        return try resolved.runtime.state(of: resolved.quest.formID).isRunning
    }

    /// Stops the quest. Its scripts retire after the running call, so a fragment that
    /// stops its own quest still reads its properties. Reached stages and the completed
    /// flag stay; a later `Start` runs `OnInit` on new instances.
    public func stopQuest(for key: ReferenceKey) throws {
        let resolved = try resolveQuest(key)
        let before = try resolved.runtime.state(of: resolved.quest.formID)
        // A stop before the quest runs does nothing, so the queued start still runs.
        guard !before.awaitsStart else { return }
        defer {
            if before.start.phase == .startUp {
                bridge.world?.questRuns.answerStartWaits(of: key, started: true)
            }
        }
        try resolved.runtime.stopQuest(resolved.quest.formID)
        bridge.world?.questRuns.retireAfterStop(key)
        // The table went with the stop, so the binding seam must not keep
        // handing the old fills to the next attach.
        bridge.world?.aliasResolution = resolved.runtime.aliasResolution()
    }

    @discardableResult
    public func incrementStat(_ name: String, by amount: Int32) -> Bool {
        bridge.worldState.incrementMiscStat(name, by: amount)
    }

    public func queryStat(_ name: String) -> Int32 {
        bridge.worldState.miscStats.value(name)
    }

    public func updateInstanceGlobal(
        _ global: ReferenceKey, for key: ReferenceKey
    ) throws -> Bool {
        let resolved = try resolveQuest(key)
        guard let word = bridge.conditionTwins.loadOrderWord(of: global) else { return false }
        return try resolved.runtime.updateInstanceGlobal(FormID(word), on: resolved.quest.formID)
    }

    public func completeQuest(for key: ReferenceKey) throws {
        let resolved = try resolveQuest(key)
        try resolved.runtime.completeQuest(resolved.quest.formID)
    }

    /// Sets one stage, then enqueues the fragments of every item whose conditions pass
    /// when it was not reached before, or each time when the quest allows repeated stages. A
    /// stopped quest starts, so scripts attach before
    /// fragments queue. A shut-down stage stops the quest; its instances retire once
    /// this call's fragments have run.
    @discardableResult
    public func setQuestStage(_ stage: UInt16, for key: ReferenceKey) throws -> Bool {
        let resolved = try resolveQuest(key)
        let id = resolved.quest.formID
        let before = try resolved.runtime.state(of: id)
        let items = PapyrusWorldStateBridge.StageItems(bridge: bridge)
            .passingItems(of: resolved.quest, stage: stage)
        let state = try resolved.runtime.setStage(stage, on: id, items: items)
        if state.isRunning || !before.isRunning {
            attachQuestScripts(resolved.quest, key: key)
        }
        if !before.isStageDone(stage) || resolved.quest.allowsRepeatedStages {
            let chosen = items ?? resolved.quest.stages.first { $0.index == stage }?
                .defaultItems ?? []
            bridge.world?.questRuns.queueQuestFragments(
                of: resolved.quest, stage: stage, key: key,
                logEntries: Set(chosen.map(Int32.init))
            )
        }
        if !state.isRunning {
            bridge.world?.questRuns.retireAfterShutDown(key)
        }
        if state.isFailed, !before.isFailed {
            bridge.natives.story.questFailed?(id)
        }
        return true
    }

    /// `FailAllObjectives()`: every shown objective, completed ones too.
    public func failAllQuestObjectives(for key: ReferenceKey) throws {
        let resolved = try resolveQuest(key)
        try resolved.runtime.failAllObjectives(on: resolved.quest.formID)
    }

    public func setQuestObjectiveDisplayed(
        _ objective: UInt16, _ isDisplayed: Bool, for key: ReferenceKey
    ) throws {
        let resolved = try resolveQuest(key)
        try resolved.runtime.setObjectiveDisplayed(
            objective, isDisplayed, on: resolved.quest.formID
        )
    }

    public func setQuestObjectiveCompleted(
        _ objective: UInt16, _ isCompleted: Bool, for key: ReferenceKey
    ) throws {
        let resolved = try resolveQuest(key)
        try resolved.runtime.setObjectiveCompleted(
            objective, isCompleted, on: resolved.quest.formID
        )
    }

    public func setQuestObjectiveFailed(
        _ objective: UInt16, _ isFailed: Bool, for key: ReferenceKey
    ) throws {
        let resolved = try resolveQuest(key)
        try resolved.runtime.setObjectiveFailed(
            objective, isFailed, on: resolved.quest.formID
        )
    }

    /// Instantiates the scripts of every running quest, at wire-up and after a load.
    /// Only a quest running from its plugin baseline, with no state yet, fills its
    /// aliases first: a started or saved quest keeps the fills it has, empty ones too
    /// (docs/skyrim/quests/state.md#when-aliases-fill). A fill failure is counted in
    /// `questAliasFillFailures`, and the quest keeps running.
    /// - Returns: instances created.
    @discardableResult
    public func attachRunningQuestScripts() -> Int {
        guard let questRuntime = bridge.questRuntime else { return 0 }
        let saved = questRuntime.resolution()
        var created = 0
        for entry in questRuntime.runningQuests() {
            if !saved.hasRuntimeState(entry.quest.formID) {
                fillAliases(of: entry.quest, key: entry.key, in: questRuntime)
            }
            created += attachQuestScripts(entry.quest, key: entry.key)
        }
        return created
    }

    /// Instantiates one running quest's scripts, as `attachRunningQuestScripts` does
    /// for all. A single start uses it, so it does not revisit every running quest.
    @discardableResult
    public func attachScripts(ofQuest id: FormID) -> Int {
        guard
            let questRuntime = bridge.questRuntime,
            let quest = questRuntime.quests.quest(id),
            let key = questRuntime.quests.key(for: id)
        else { return 0 }
        if !questRuntime.resolution().hasRuntimeState(id) {
            fillAliases(of: quest, key: key, in: questRuntime)
        }
        return attachQuestScripts(quest, key: key)
    }

    private func fillAliases(of quest: Quest, key: ReferenceKey, in runtime: any QuestAccess) {
        do {
            try runtime.fillAliases(of: quest, key: key)
        } catch {
            bridge.runState.questAliasFillFailures += 1
        }
    }

    // MARK: - Aliases

    /// `ForceRefTo` and `Clear`: writes the fill, then moves the alias scripts to the
    /// new reference, so they get `OnInit` there as a fresh fill does.
    func forceAlias(_ slot: PapyrusAliasSlot, to reference: ReferenceKey?) throws {
        let resolved = try resolveQuest(slot.quest)
        try resolved.runtime.forceAlias(slot.aliasID, to: reference, on: resolved.quest.formID)
        syncAliasScripts(of: slot, resolved)
    }

    /// `ForceLocationTo` and `LocationAlias.Clear`. A location alias carries no scripts
    /// OpenSky attaches, so only the fill changes.
    func forceLocationAlias(
        _ slot: PapyrusAliasSlot, to location: ResolvedFormID?
    ) throws {
        let resolved = try resolveQuest(slot.quest)
        try resolved.runtime.forceLocationAlias(
            slot.aliasID, to: location, on: resolved.quest.formID
        )
        bridge.world?.aliasResolution = resolved.runtime.aliasResolution()
    }

    private func syncAliasScripts(of slot: PapyrusAliasSlot, _ resolved: ResolvedQuestBridge) {
        bridge.world?.aliasResolution = resolved.runtime.aliasResolution()
        bridge.world?.questRuns.retireAliasScripts(of: slot)
        if attempt({ try resolved.runtime.state(of: resolved.quest.formID).isRunning }) == true {
            attachQuestScripts(resolved.quest, key: slot.quest)
        }
    }

    // MARK: - Private

    /// One quest named by a Papyrus handle: the record behind it and the
    /// runtime that mutates it.
    struct ResolvedQuestBridge {
        let quest: Quest
        let runtime: any QuestAccess
    }

    func resolveQuest(_ key: ReferenceKey) throws -> ResolvedQuestBridge {
        guard let questRuntime = bridge.questRuntime else {
            throw PapyrusQuestBridgeError.noQuestData
        }
        guard let quest = questRuntime.quests.quest(key: key) else {
            throw QuestError.unknownQuest(
                questRuntime.quests.formID(for: key) ?? FormID(0)
            )
        }
        return ResolvedQuestBridge(quest: quest, runtime: questRuntime)
    }

    /// In the game a quest's scripts exist whether it runs or not, and a persistent
    /// reference keeps its scripts while unloaded. OpenSky attaches them on first use.
    func attachOnUse(_ key: ReferenceKey) -> Bool {
        if attachIdleQuest(key) {
            return true
        }
        guard
            let world = bridge.world, bridge.cellLocation(of: key) == nil,
            let placement = bridge.ports.references?.pluginPlacement(of: key)
        else { return false }
        let resolver = bridge.formIDResolver ?? FormIDResolver(pluginName: "", masters: [])
        return world.lifecycle.attachUnloaded(placement.entry, formIDResolver: resolver) > 0
    }

    /// The scripts `attachOnUse` would attach for `key`, so an attach can load them first.
    func scriptsOfTarget(_ key: ReferenceKey) -> [String] {
        if let quest = bridge.questRuntime?.quests.quest(key: key) {
            return bridge.world?.questRuns.attachedScripts(of: quest).map(\.name) ?? []
        }
        guard
            bridge.cellLocation(of: key) == nil,
            let entry = bridge.ports.references?.pluginPlacement(of: key)?.entry
        else {
            return []
        }
        return entry.scripts.filter { !$0.isRemoved }.map(\.name)
    }

    private func attachIdleQuest(_ key: ReferenceKey) -> Bool {
        guard
            bridge.world?.lifecycle.hasDeferredWork(forQuest: key) == false,
            let quest = bridge.questRuntime?.quests.quest(key: key), !quest.script.scripts.isEmpty
        else {
            return false
        }
        return attachQuestScripts(quest, key: key, waitsForTargets: false) > 0
    }

    /// A quest's scripts, bound with the master list of the plugin whose record won.
    /// A synthetic session with no resolver binds against an empty master list,
    /// which resolves only same-plugin FormIDs — the same fallback the
    /// reference path takes.
    @discardableResult
    func attachQuestScripts(
        _ quest: Quest,
        key: ReferenceKey,
        waitsForTargets: Bool = true
    ) -> Int {
        guard let world = bridge.world else { return 0 }
        let aliases = bridge.questRuntime
            .flatMap { element in attempt { try element.aliasState(of: quest.formID) } } ??
            .empty
        // The binding seam is refreshed before the attach rather than after,
        // because the properties bound during it are exactly the alias-typed
        // ones this quest just filled.
        world.aliasResolution = bridge.questRuntime?.aliasResolution() ?? .empty
        if let newest = aliases.fills.last {
            world.lastQuestAliasFill =
                "\(quest.editorID ?? quest.formID.description)"
                    + "[\(newest.aliasID)] -> \(newest.reference.description)"
        }
        let resolver = bridge.questRuntime?.quests.sourceResolver(of: quest.formID)
            ?? bridge.formIDResolver
            ?? FormIDResolver(pluginName: "", masters: [])
        return world.questRuns.attachQuest(
            quest, key: key, formIDResolver: resolver, aliases: aliases,
            waitsForTargets: waitsForTargets
        )
    }
}

extension PapyrusWorldStateBridge.QuestScripts: PapyrusWorldQuestBridge {}

extension PapyrusWorldStateBridge {
    /// The stage items whose conditions pass.
    struct StageItems {
        let bridge: PapyrusWorldStateBridge

        /// Every stage item whose conditions pass: "The script fragments will be run for all
        /// entries where the conditions pass" (<https://ck.uesp.net/wiki/Quest_Stages_Tab>).
        /// Nil without an evaluator.
        func passingItems(of quest: Quest, stage: UInt16) -> [Int]? {
            let entries = quest.stages.first { $0.index == stage }?.logEntries ?? []
            guard var evaluator = bridge.natives.session.conditionEvaluator?() else { return nil }
            evaluator.context.subject = .player
            evaluator.context.aliasQuest = quest.formID
            evaluator.context.formIDTranslation = bridge.questRuntime?.quests
                .translation(of: quest.formID)
            return entries.indices.filter { evaluator.evaluate(entries[$0].conditions).isTrue }
        }
    }
}
