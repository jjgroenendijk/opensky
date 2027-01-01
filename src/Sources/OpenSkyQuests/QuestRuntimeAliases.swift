// The alias half of `QuestRuntime`: when a quest's alias table is filled,
// cleared, and read. `QuestAliasFiller` derives the table at a start, and
// `ForceRefTo` and `Clear` change one alias. Aliases fill when the quest starts and
// clear when it stops. See docs/skyrim/quests/state.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

extension QuestRuntime {
    // MARK: - Reading

    /// Filled aliases of the quest `id` names. An untouched or stopped quest
    /// reads as the empty table rather than as nil, exactly as an untouched
    /// objective reads as all-false.
    ///
    /// - Throws: `QuestError.unknownQuest`, `QuestError.unresolvedQuestKey`.
    public func aliasState(of id: FormID) throws -> QuestAliasState {
        guard quests.quest(id) != nil else {
            throw QuestError.unknownQuest(id)
        }
        guard let key = quests.key(for: id) else {
            throw QuestError.unresolvedQuestKey(id)
        }
        return store.component(QuestAliasState.self, for: key) ?? .empty
    }

    /// Reference currently filling one alias, or nil when the alias is empty,
    /// the quest defines no such alias, or no quest is named.
    ///
    /// The lookup shape the Papyrus binding seam and the condition evaluator
    /// both need: a VMAD alias property and a `questAlias` run-on each arrive
    /// holding a quest plus an alias number and nothing else.
    public func aliasReference(alias aliasID: UInt32, in id: FormID) -> ReferenceKey? {
        guard let key = quests.key(for: id) else { return nil }
        return store.component(QuestAliasState.self, for: key)?.reference(forAlias: aliasID)
    }

    /// Location currently filling one ALLS alias.
    func aliasLocation(alias aliasID: UInt32, in id: FormID) -> ResolvedFormID? {
        guard let key = quests.key(for: id) else { return nil }
        return store.component(QuestAliasState.self, for: key)?.location(forAlias: aliasID)
    }

    /// The seam conditions read alias fills through, built the same way
    /// `resolution()` builds the quest-state seam.
    public func aliasResolution() -> QuestAliasResolution {
        store.derived(QuestAliasResolution.self, from: quests) {
            QuestAliasResolution(defaults: quests, tables: aliasTables())
        }
    }

    /// References in a filled alias with the Quest Object flag. Only a running
    /// quest has an alias table, so a stopped quest frees its items. A quest that holds
    /// `target` in such an alias is left out.
    public func questObjectReferences(
        exceptOfQuestsHolding target: ReferenceKey? = nil
    ) -> Set<ReferenceKey> {
        AliasFill(owner: self).questObjectReferences(exceptOfQuestsHolding: target)
    }

    /// The filled aliases of each quest that starts, runs, or stops.
    func aliasTables() -> [ReferenceKey: QuestAliasState] {
        var tables: [ReferenceKey: QuestAliasState] = [:]
        for key in quests.sortedKeys {
            if let state = store.component(QuestAliasState.self, for: key) {
                tables[key] = state
            }
        }
        return tables
    }

    // MARK: - Filling

    /// Fills `quest`'s aliases and stores the table, unless a non-optional alias
    /// could not be filled. A second start on a running quest does not refill.
    /// - Throws: `QuestError.aliasFillFailed`; nothing is written then.
    /// - Returns: the table as stored, and why any alias stayed empty.
    @discardableResult
    public func fillAliases(of quest: Quest, key: ReferenceKey) throws -> QuestAliasFillResult {
        try fillAliases(of: quest, key: key, event: nil)
    }

    @discardableResult
    public func fillAliases(
        of quest: Quest,
        key: ReferenceKey,
        event: StoryEventData?
    ) throws -> QuestAliasFillResult {
        try AliasFill(owner: self).fillAliases(of: quest, key: key, event: event)
    }

    /// Adds what the world state knows about references outside the loaded area:
    /// the enable state, through the enable parent, and the deleted flag.
    private func withSavedState(_ search: QuestReferenceSearch) -> QuestReferenceSearch {
        AliasFill(owner: self).withSavedState(search)
    }

    /// Makes each requested reference only once the quest may start, so a refused
    /// start leaves nothing behind in the world.
    private func creating(_ result: QuestAliasFillResult) -> QuestAliasFillResult {
        WorldEffects(owner: self).creating(result)
    }

    // MARK: - Forcing

    @discardableResult
    public func forceAlias(
        _ aliasID: UInt32, to reference: ReferenceKey?, on id: FormID
    ) throws -> QuestAliasState {
        let state = try changeAlias(aliasID, on: id) { state in
            reference.map { state.filling(aliasID, with: $0) } ?? state.clearing(aliasID)
        }
        storeAliasText(aliasID, storedObject(of: reference), on: id)
        return state
    }

    @discardableResult
    public func forceLocationAlias(
        _ aliasID: UInt32, to location: ResolvedFormID?, on id: FormID
    ) throws -> QuestAliasState {
        let state = try changeAlias(aliasID, on: id) { state in
            location.map { state.fillingLocation(aliasID, with: $0) } ?? state.clearing(aliasID)
        }
        storeAliasText(aliasID, location.flatMap { aliasLocationObject?($0) }, on: id)
        return state
    }

    /// An empty table is stored as no component, like a stopped quest's.
    private func changeAlias(
        _ aliasID: UInt32, on id: FormID, _ change: (QuestAliasState) -> QuestAliasState
    ) throws -> QuestAliasState {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        guard quest.alias(id: aliasID) != nil else {
            throw QuestError.unknownAlias(quest: id, alias: aliasID)
        }
        guard let key = quests.key(for: id) else { throw QuestError.unresolvedQuestKey(id) }
        let old = store.component(QuestAliasState.self, for: key) ?? .empty
        let state = change(old)
        if state.isEmpty {
            store.reset(.questAliases, for: key)
        } else {
            store.set(state, for: key)
        }
        reportAliasData(of: quest, old: old, new: state)
        let run = store.component(QuestRuntimeState.self, for: key)?.run ?? 0
        renameAliases(of: quest, old: old, new: state, run: run)
        return state
    }

    /// Drops the quest's alias table. Called by `stopQuest`, and by nothing
    /// else: a quest that is merely not running any more still owns its
    /// stages, but an alias is a live pointer into the world and holding one
    /// past the stop would keep a reference reserved forever.
    ///
    /// - Returns: true when a table was actually removed.
    @discardableResult
    public func clearAliases(key: ReferenceKey) -> Bool {
        aliasFills.forget(key)
        let old = store.component(QuestAliasState.self, for: key)
        let cleared = store.reset(.questAliases, for: key)
        if let old, let quest = quests.quest(key: key) {
            reportAliasData(of: quest, old: old, new: .empty)
            renameAliases(of: quest, old: old, new: .empty, run: 0)
        }
        return cleared
    }

    private func reportAliasData(of quest: Quest, old: QuestAliasState, new: QuestAliasState) {
        WorldEffects(owner: self).reportAliasData(of: quest, old: old, new: new)
    }
}

extension QuestRuntime {
    /// Fills quest aliases and lists the references they hold.
    struct AliasFill {
        let owner: QuestRuntime

        func questObjectReferences(
            exceptOfQuestsHolding target: ReferenceKey?
        ) -> Set<ReferenceKey> {
            let quests = owner.quests
            var references: Set<ReferenceKey> = []
            for (key, table) in owner.aliasTables() {
                guard let quest = quests.quest(key: key) else { continue }
                let held = table.fills
                    .filter { quest.alias(id: $0.aliasID)?.flags.contains(.questObject) == true }
                    .map(\.reference)
                if let target, held.contains(target) {
                    continue
                }
                references.formUnion(held)
            }
            return references
        }

        @discardableResult
        func fillAliases(
            of quest: Quest,
            key: ReferenceKey,
            event: StoryEventData?
        ) throws -> QuestAliasFillResult {
            owner.aliasFills.dropWaitingFill(of: key)
            return try settledFill(of: quest, key: key)
                ?? finish(search(quest, key: key, event: event), of: quest, key: key)
        }

        /// Fills until the time is used up. Returns false when the fill waits for a later call.
        func goOnFilling(
            _ quest: Quest, key: ReferenceKey, event: StoryEventData?, hasTime: () -> Bool
        ) throws -> Bool {
            guard try settledFill(of: quest, key: key) == nil else { return true }
            let (store, memo) = (owner.store, owner.aliasFills)
            var job: QuestAliasFillJob
            if let waiting = memo.waitingFill(of: key, store: store) {
                job = waiting
                let tables = owner.aliasTables()
                job.refresh(scope: scope(of: quest, key: key, tables: tables), running: tables)
            } else {
                job = self.job(quest, key: key, event: event)
            }
            memo.dropWaitingFill()
            guard job.run(hasTime: hasTime) else {
                memo.keepWaiting(job, of: key, store: store)
                return false
            }
            _ = try finish(job.pass.result, of: quest, key: key)
            return true
        }

        /// The fill this run already has, or nil when the quest must search.
        private func settledFill(
            of quest: Quest, key: ReferenceKey
        ) throws -> QuestAliasFillResult? {
            let store = owner.store
            if let existing = store.component(QuestAliasState.self, for: key), !existing.isEmpty {
                return QuestAliasFillResult(
                    state: existing, skipped: QuestAliasTally(), unfilledRequired: []
                )
            }
            let current = try owner.state(of: quest.formID)
            switch owner.aliasFills.outcome(of: key, state: current, store: store) {
            case .success:
                return QuestAliasFillResult(
                    state: .empty, skipped: QuestAliasTally(), unfilledRequired: []
                )
            case let .failure(error): throw error
            case nil: return nil
            }
        }

        /// Stores the table of a fill that is over, or throws when the quest may not start.
        private func finish(
            _ result: QuestAliasFillResult, of quest: Quest, key: ReferenceKey
        ) throws -> QuestAliasFillResult {
            let store = owner.store
            let current = try owner.state(of: quest.formID)
            guard result.canStartQuest else {
                let error = QuestError.aliasFillFailed(
                    quest: quest.formID, aliases: result.unfilledRequired
                )
                owner.aliasFills.record(key, state: current, store: store, failure: error)
                throw error
            }
            let filled = owner.creating(result)
            if filled.state.isEmpty {
                owner.aliasFills.record(key, state: current, store: store, failure: nil)
            } else {
                store.set(filled.state, for: key)
                owner.reportAliasData(of: quest, old: .empty, new: filled.state)
            }
            return filled
        }

        /// Fills every alias as the world is now, and stores nothing. An external alias reads
        /// another quest in every phase, not only a running one
        /// (docs/skyrim/quests/alias-fills.md#external-alias-reference).
        func search(
            _ quest: Quest, key: ReferenceKey, event: StoryEventData?
        ) -> QuestAliasFillResult {
            var job = job(quest, key: key, event: event)
            _ = job.run { true }
            return job.pass.result
        }

        private func scope(
            of quest: Quest, key: ReferenceKey, tables: [ReferenceKey: QuestAliasState]
        ) -> QuestAliasSearchScope? {
            let quests = owner.quests
            return owner.referenceSearch?().map { found in
                let search = owner.withSavedState(found)
                return QuestAliasSearchScope(
                    search: search, questKey: key, quests: quests, otherTables: tables,
                    translation: quests.translation(of: quest.formID),
                    ignoresReserved: owner.aliasFills.isNewGamePass
                )
            }
        }

        private func job(
            _ quest: Quest, key: ReferenceKey, event: StoryEventData?
        ) -> QuestAliasFillJob {
            let (quests, tables) = (owner.quests, owner.aliasTables())
            return QuestAliasFillJob(aliases: quest.aliases, pass: QuestAliasFillPass(
                resolver: quests.sourceResolver(of: quest.formID),
                locations: owner.locations,
                event: event,
                scope: scope(of: quest, key: key, tables: tables),
                quest: quest.formID,
                translation: quests.translation(of: quest.formID),
                running: tables
            ))
        }

        func withSavedState(_ search: QuestReferenceSearch) -> QuestReferenceSearch {
            var search = search
            let store = owner.store
            search.isDeleted = { key in
                store.component(ReferenceDeletionState.self, for: key)?.isDeleted ?? false
            }
            let persistent = search.persistent
            let isDisabledPersistent = { @MainActor @Sendable (key: ReferenceKey) -> Bool? in
                guard let persistent else { return nil }
                let enable = EnableParentResolver(
                    delta: { store.delta(for: $0) }, parent: { persistent.entry(for: $0) }
                )
                return persistent[key].map { !enable.isEnabled($0) }
            }
            search.isDisabledOutside = { isDisabledPersistent($0) ?? false }
            if let lists = owner.locations?.listedEnableStates {
                let loaded = search.references
                let isDisabled = search.isDisabled
                search.isDisabledOutsideMemory = { key in
                    lists.isDisabled(
                        key,
                        parentIsDisabled: { parent in
                            loaded[parent] == nil
                                ? isDisabledPersistent(parent) : isDisabled(parent)
                        },
                        savedIsEnabled: {
                            store.component(ReferenceEnableState.self, for: $0)?.isEnabled
                        }
                    )
                }
            }
            return search
        }
    }
}

extension QuestRuntime {
    /// What quest changes do to the world: created references, alias reports, and queued quests.
    struct WorldEffects {
        let owner: QuestRuntime
    }
}

extension QuestRuntime.WorldEffects {
    /// Makes each requested reference only once the quest may start, so a refused
    /// start leaves nothing behind in the world.
    func creating(_ result: QuestAliasFillResult) -> QuestAliasFillResult {
        guard
            let referenceCreator = owner.referenceCreator,
            !result.creations.isEmpty else { return result }
        var state = result.state
        for creation in result.creations {
            if let created = referenceCreator(creation) {
                state = state.filling(creation.aliasID, with: created)
                if creation.startsDisabled {
                    owner.store.set(ReferenceEnableState.disabled, for: created)
                }
            }
        }
        return QuestAliasFillResult(
            state: state, skipped: result.skipped, unfilledRequired: result.unfilledRequired,
            creations: result.creations
        )
    }

    func reportAliasData(of quest: Quest, old: QuestAliasState, new: QuestAliasState) {
        guard let aliasDataChanged = owner.aliasDataChanged else { return }
        let changes = QuestAliasData.changes(
            aliases: quest.aliases, resolver: owner.quests.sourceResolver(of: quest.formID),
            old: old, new: new
        )
        if !changes.isEmpty {
            aliasDataChanged(changes)
        }
    }

    /// A journal entry that completes its quest queues the start of its next quest,
    /// unless that quest runs (docs/skyrim/quests/flags.md#next-quest).
    func queueNextQuests(of stage: Quest.Stage, items: [Int], in quest: Quest) {
        let translation = owner.quests.translation(of: quest.formID)
        for item in items where stage.logEntries.indices.contains(item) {
            let entry = stage.logEntries[item]
            guard
                entry.text != nil, entry.flags.contains(.completeQuest),
                let next = entry.nextQuest.map({ translation?($0) ?? $0 }),
                let target = owner.quests.quest(next),
                let state = attempt({ try owner.state(of: next) }),
                !state.isBusy, !state.awaitsStart,
                !(target.runsOnce && state.start.hasRun)
            else { continue }
            _ = attempt { try owner.queueStart(next, stage: nil) }
        }
    }

    func pendingStarts() -> [QuestPendingStart] {
        owner.store.derived(QuestPendingStartList.self, from: owner.quests) {
            var found: [QuestPendingStart] = []
            for entry in owner.runtimeQuests() where entry.state.start.phase != .idle {
                guard let key = owner.quests.key(for: entry.quest.formID) else { continue }
                found.append(QuestPendingStart(
                    quest: entry.quest, key: key, start: entry.state.start
                ))
            }
            return QuestPendingStartList(starts: found.sorted { $0.start.order < $1.start.order })
        }.starts
    }
}
