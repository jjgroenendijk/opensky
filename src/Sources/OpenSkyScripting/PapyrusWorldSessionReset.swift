// The end of a script session: a load and a new game make every script object again
// (docs/skyrim/scripting/script-lifetime.md#the-order-in-a-new-game).

import Foundation
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.Lifecycle {
    /// Drops every script instance with its events, timers, and waits. The cells that are
    /// attached now attach their scripts again at their next rebuild.
    public func resetSession() {
        world.cellsToReattach.formUnion(world.attachedByCell.keys)
        world.cellsToReattach.formUnion(world.deferredScriptWork.compactMap(\.cell))
        world.deferredScriptWork = []
        world.eventQueue = []
        world.drainCursor = world.drainCursor.map { _ in 0 }
        for key in world.instancesByKey.keys.sorted() {
            world.lifecycle.retire(key)
        }
        world.effectScripts = PapyrusEffectScripts()
        world.heldEffectScripts = PapyrusHeldEffectScripts()
        world.firedOnInit = []
        world.pendingOnInit = []
        world.retiringKeys = []
        world.persistentKeys = []
        world.dialogueInstanceKeys = []
        world.attachedByCell = [:]
        world.attached = PapyrusAttachedReferences()
        world.cellLoadedReferences = [:]
        world.itemHolders = [:]
        resetQuests()
    }

    private func resetQuests() {
        world.questInstanceKeys = []
        world.questAliasInstanceKeys = [:]
        world.aliasSlotsByInstance = [:]
        world.stoppedAliasKeys = []
        world.handlesToReuse = [:]
        world.waitingResets = [:]
        world.questRestarts = []
        world.stoppingStartRequests = []
        world.latentQuestWaits = []
        world.storyWalkWaits = [:]
        world.restoredStoryWaits = []
    }
}
