// The reset of quest and alias scripts at a start: new variables, properties, and state,
// and `OnInit` again (docs/skyrim/scripting/papyrus-quests.md#instances).

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

/// The work of an instance that its reset leaves in place.
nonisolated struct PapyrusResetWork: OptionSet {
    let rawValue: Int

    /// A call that waits goes on after the reset and sees the new values.
    static let calls = Self(rawValue: 1)
    static let events = Self(rawValue: 2)
}

/// A reset that waits because a call holds the lock of the script.
struct PapyrusWaitingReset {
    let item: PapyrusAttachItem
    let formIDResolver: FormIDResolver
}

extension PapyrusWorldRuntime.QuestScriptRuns {
    /// Resets the scripts an earlier run of `quest` left. `plan` holds the scripts that the
    /// attach after this makes again; the others go. A locked script is reset later.
    func resetScripts(
        of quest: ReferenceKey, to plan: [PapyrusAttachItem], formIDResolver: FormIDResolver
    ) {
        let locked = world.busyInstances
        let items = Dictionary(plan.map { ($0.key, $0) }) { first, _ in first }
        for key in scriptKeys(of: quest).sorted() {
            world.stoppedAliasKeys.remove(key)
            guard let item = items[key] else {
                dropScript(key, of: quest)
                continue
            }
            guard world.instancesByKey[key] != nil else { continue }
            if locked.contains(key) {
                world.waitingResets[key] = PapyrusWaitingReset(
                    item: item, formIDResolver: formIDResolver
                )
            } else {
                clear(key, keeping: .calls)
            }
        }
    }

    /// Resets each script whose lock is free now. Its `OnInit` runs before the events that
    /// came while it waited.
    func runWaitingResets() {
        guard !world.waitingResets.isEmpty else { return }
        let locked = world.busyInstances
        for (key, reset) in world.waitingResets.sorted(by: { $0.key < $1.key })
            where !locked.contains(key)
        {
            world.waitingResets[key] = nil
            guard world.instancesByKey[key] != nil else { continue }
            clear(key, keeping: [.calls, .events])
            guard world.lifecycle.instantiate(reset.item) else { continue }
            world.lifecycle.bind(
                plan: [reset.item], created: [key], formIDResolver: reset.formIDResolver
            )
            world.pendingOnInit.insert(key)
            let start = world.eventQueue.firstIndex { $0.target == key }
            world.eventQueue.insert(
                PapyrusScriptEvent(
                    target: key, functionName: PapyrusEngineEvents.onInit, arguments: []
                ),
                at: start ?? world.eventQueue.endIndex
            )
        }
    }

    /// The next instance takes the same handle, so the ones other scripts hold stay valid.
    private func clear(_ key: PapyrusInstanceKey, keeping kept: PapyrusResetWork) {
        world.handlesToReuse[key] = world.instancesByKey[key]
        PapyrusWorldRuntime.Lifecycle.ScriptBinding(owner: world.lifecycle)
            .retire(key, keeping: kept)
        world.firedOnInit.remove(key)
    }
}
