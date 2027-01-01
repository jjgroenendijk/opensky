// The steps of a queued start and of a stop. The scripting world moves a quest from one
// step to the next. See docs/skyrim/quests/start-and-stop.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

/// The cached list behind `pendingStarts()`.
struct QuestPendingStartList {
    let starts: [QuestPendingStart]
}

extension QuestRuntime {
    @discardableResult
    public func queueStart(
        _ id: FormID, stage: UInt16?
    ) throws -> QuestRuntimeState {
        let next = nextQueueOrder
        return try change(id) { $0.queueingStart(order: next, stage: stage) }
    }

    /// The place behind every script start and priority event that waits. Both kinds share
    /// one line (docs/skyrim/quests/start-and-stop.md#the-queue).
    public var nextQueueOrder: UInt32 {
        let events = store.component(StoryManagerState.self, for: .player)?.priorityEvents ?? []
        return max(
            pendingStarts().map(\.start.order).max() ?? 0, events.map(\.order).max() ?? 0
        ) &+ 1
    }

    public func pendingStarts() -> [QuestPendingStart] {
        WorldEffects(owner: self).pendingStarts()
    }

    @discardableResult
    public func prepareStart(_ id: FormID, event: StoryEventData?) throws -> QuestRuntimeState {
        aliasFills.dropWaitingFill(of: quests.key(for: id))
        _ = try continueStart(id, event: event) { true }
        return try state(of: id)
    }

    public func continueStart(
        _ id: FormID, event: StoryEventData?, hasTime: () -> Bool
    ) throws -> Bool {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        guard let key = quests.key(for: id) else { throw QuestError.unresolvedQuestKey(id) }
        let wasCompleted = try state(of: id).isCompleted
        if aliasFills.waitingFill(of: key, store: store) == nil {
            WorldEffects(owner: self).keepRun(of: quest)
        }
        do {
            guard
                try AliasFill(owner: self).goOnFilling(
                    quest, key: key, event: event, hasTime: hasTime
                )
            else { return false }
        } catch {
            clearAliases(key: key)
            _ = try change(id) { $0.cancellingStart() }
            throw error
        }
        if wasCompleted {
            uncountCompletion(of: quest)
        }
        _ = try change(id) { $0.preparedForStart(event: event) }
        return true
    }

    /// Fills the aliases of a quest that then starts at once. False when the fill waits.
    func fillForStart(
        _ id: FormID, event: StoryEventData, hasTime: () -> Bool
    ) throws -> Bool {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        guard let key = quests.key(for: id) else { throw QuestError.unresolvedQuestKey(id) }
        return try AliasFill(owner: self).goOnFilling(
            quest, key: key, event: event, hasTime: hasTime
        )
    }

    public func fillWouldFail(_ id: FormID) -> Bool {
        guard
            let quest = quests.quest(id), let key = quests.key(for: id),
            store.component(QuestAliasState.self, for: key)?.isEmpty ?? true
        else { return false }
        return !AliasFill(owner: self).search(quest, key: key, event: nil).canStartQuest
    }

    @discardableResult
    public func beginStartUp(_ id: FormID) throws -> QuestRuntimeState {
        let quest = quests.quest(id)
        return try change(id) { state in
            quest.map { startingRun(state.startingUp(), $0) } ?? state.startingUp()
        }
    }

    @discardableResult
    public func finishStart(_ id: FormID) throws -> QuestRuntimeState {
        try change(id) { $0.finishingStart() }
    }

    @discardableResult
    public func requestStop(_ id: FormID) throws -> QuestRuntimeState {
        try change(id) { $0.requestingStop() }
    }

    @discardableResult
    public func resetQuest(_ id: FormID) throws -> QuestRuntimeState {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        let before = try state(of: id)
        if before.isCompleted {
            uncountCompletion(of: quest)
        }
        WorldEffects(owner: self)
            .recordJournal(of: quest, from: before, to: before.clearingProgress())
        return try change(id) { state in
            let cleared = state.clearingProgress()
            guard !state.isStopping else { return cleared }
            if quest.flags.contains(.startGameEnabled) {
                return state.isBusy ? cleared : cleared.preparedForStart()
            }
            return state.isRunning ? cleared.requestingStop() : cleared
        }
    }

    @discardableResult
    public func beginShutDown(_ id: FormID) throws -> [UInt16] {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        let state = try change(id) { $0.shuttingDown() }
        var seen: Set<UInt16> = []
        return quest.stages.filter { stage in
            stage.flags.contains(.shutDownStage)
                && (quest.allowsRepeatedStages || !state.isStageDone(stage.index))
                && seen.insert(stage.index).inserted
        }.map(\.index).sorted()
    }

    @discardableResult
    public func finishStop(_ id: FormID) throws -> QuestRuntimeState {
        guard let quest = quests.quest(id) else { throw QuestError.unknownQuest(id) }
        if let key = quests.key(for: id) {
            clearAliases(key: key)
        }
        return try change(id) { endingRun($0.finishingStop(), of: quest) }
    }

    private func change(
        _ id: FormID, _ body: (QuestRuntimeState) -> QuestRuntimeState
    ) throws -> QuestRuntimeState {
        guard quests.quest(id) != nil else { throw QuestError.unknownQuest(id) }
        guard let key = quests.key(for: id) else { throw QuestError.unresolvedQuestKey(id) }
        let updated = try body(state(of: id))
        store.set(updated, for: key)
        return updated
    }
}
