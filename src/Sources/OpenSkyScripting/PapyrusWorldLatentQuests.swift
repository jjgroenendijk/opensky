// `SetStage` and `Start` are latent: they return once the fragments of the stage they
// set have run (<https://ck.uesp.net/wiki/SetCurrentStageID_-_Quest>).
// See docs/skyrim/scripting/papyrus-quests.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyScriptingInterface

nonisolated struct PapyrusLatentQuestWait: Equatable, Sendable {
    let token: UInt64
    let quest: ReferenceKey
    let value: PapyrusValue
    /// Set while the wait is for a queued quest start, not yet for fragments.
    var start: StartWait?
    /// The fragments the call queued. Nil waits for every fragment of the quest, as a
    /// restored call does.
    var tickets: Range<UInt64>?

    enum StartWait: Equatable, Sendable {
        case only
        case thenFragments
    }
}

extension PapyrusWorldRuntime.QuestScriptRuns {
    /// Returns `value` now when every fragment in `tickets` has ended, else waits for them.
    /// A fragment that calls `SetStage` waits for its own fragments, not for itself.
    func awaitQuestFragments(
        of quest: ReferenceKey, tickets: Range<UInt64>, answering value: PapyrusValue
    ) -> PapyrusNativeResult {
        let scriptsLoad = world.lifecycle.hasDeferredWork(forQuest: quest)
        guard scriptsLoad || hasPendingFragments(in: tickets) else { return .returned(value) }
        let token = world.nextLatentQuestToken
        world.nextLatentQuestToken &+= 1
        world.latentQuestWaits.append(PapyrusLatentQuestWait(
            token: token,
            quest: quest,
            value: value,
            tickets: scriptsLoad ? nil : tickets
        ))
        return .suspended(.external(token))
    }

    /// A fragment is pending from the moment it is queued until its last instruction ran,
    /// waits in latent calls included.
    func hasPendingFragments(of quest: ReferenceKey) -> Bool {
        world.lifecycle.hasDeferredWork(forQuest: quest)
            || world.eventQueue.contains {
                $0.fragmentTicket != nil && $0.target.reference == quest
            }
            || world.suspensionTracker.fragments.contains { $0.instance.reference == quest }
    }

    private func hasPendingFragments(in tickets: Range<UInt64>) -> Bool {
        guard !tickets.isEmpty else { return false }
        return world.eventQueue.contains { $0.fragmentTicket.map(tickets.contains) ?? false }
            || world.suspensionTracker.fragments.contains { tickets.contains($0.ticket) }
    }

    func answerLatentQuestWaits() {
        world.latentQuestWaits.removeAll { wait in
            guard wait.start == nil else { return false }
            let isPending = wait.tickets.map(hasPendingFragments(in:))
                ?? hasPendingFragments(of: wait.quest)
            return !isPending && world.scheduler.answer(wait.token, returning: wait.value)
        }
    }
}

extension PapyrusWorldRuntime.QuestScriptRuns {
    /// Every script instance of `quest` and of its aliases.
    func scriptKeys(of quest: ReferenceKey) -> Set<PapyrusInstanceKey> {
        world.questInstanceKeys.filter { $0.reference == quest }
            .union(world.questAliasInstanceKeys[quest] ?? [])
    }

    /// The end of a stop: the registrations of the quest and its aliases go. The scripts
    /// stay with their variables, and a call inside `Utility.Wait` goes on.
    func endRun(of quest: ReferenceKey) {
        for key in scriptKeys(of: quest) {
            world.endRegistrations(of: key)
        }
        world.stoppedAliasKeys.formUnion(world.questAliasInstanceKeys[quest] ?? [])
    }

    /// A start resets the scripts an earlier run left: new variables, properties, and
    /// state, and `OnInit` again.
    func resetScripts(of quest: ReferenceKey) {
        let keys = scriptKeys(of: quest)
        guard !keys.isEmpty else { return }
        // The same instances go on, so the handles other scripts hold stay valid.
        for key in keys {
            world.handlesToReuse[key] = world.instancesByKey[key]
        }
        detachQuest(key: quest)
    }

    /// Drops the quest's queued events, for a stop that runs no shut-down stage.
    func dropEvents(of quest: ReferenceKey) {
        if let cursor = world.drainCursor {
            world.drainCursor = cursor - world.eventQueue.prefix(cursor)
                .count { $0.target.reference == quest }
        }
        world.eventQueue.removeAll { $0.target.reference == quest }
    }

    /// Whether the alias script `event` names left its reference when its quest stopped.
    /// What it registers for itself after that still arrives.
    func isDeaf(to event: PapyrusScriptEvent) -> Bool {
        world.stoppedAliasKeys.contains(event.target)
            && !Self.ownEvents.contains(event.functionName.lowercased())
    }

    private static var ownEvents: Set<String> {
        ["oninit", "onupdate", "onupdategametime"]
    }

    /// Lets a new alias of any quest use the script and reference of a stopped one.
    func releaseStoppedAlias(_ key: PapyrusInstanceKey) {
        guard world.stoppedAliasKeys.remove(key) != nil else { return }
        world.lifecycle.retire(key)
        for quest in world.questAliasInstanceKeys.keys {
            world.questAliasInstanceKeys[quest]?.remove(key)
        }
        world.firedOnInit.remove(key)
    }
}

extension PapyrusWorldRuntime {
    /// Drops what `key` registered for: updates, sleep, tracked stats, line of sight, and
    /// animation events.
    func endRegistrations(of key: PapyrusInstanceKey) {
        updateTimers.removeAll(for: key)
        sleepListeners.remove(key)
        trackedStatListeners.remove(key)
        lineOfSight.unregisterAll(key)
        for (sender, names) in animationEventListeners {
            for (name, listeners) in names where listeners.contains(key) {
                animationEventListeners[sender]?[name]?.remove(key)
            }
        }
    }
}
