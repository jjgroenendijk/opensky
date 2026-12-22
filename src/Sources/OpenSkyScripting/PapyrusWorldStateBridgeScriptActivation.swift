// `Activate` from a script: what a use of the target by that activator does.
// See docs/skyrim/scripting/papyrus-activation.md#world-natives.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.Activations {
    /// The answer of `Activate`. The player goes through the app's use-key path.
    func scriptActivate(
        _ target: ReferenceKey, by activator: ReferenceKey, defaultProcessingOnly: Bool
    ) -> Bool {
        if
            let world = bridge.world,
            world.currentActivationDepth >= PapyrusWorldRuntime.maximumActivationDepth
        {
            return !activateOne(target, by: activator, togglesOpen: false).cappedByRecursion
        }
        let kind = bridge.gameNatives.activationKind?(target)
        guard kind != .fixed else { return false }
        if
            activator == bridge.playerKey,
            let used = bridge.gameNatives.playerActivate?(target, defaultProcessingOnly)
        {
            return used
        }
        if !defaultProcessingOnly, bridge.scriptState.isActivationBlocked(target) {
            activateOne(target, by: activator, togglesOpen: false)
            return false
        }
        guard
            passesParentOnly(target, activator: activator),
            kind != .furniture || activator == bridge.playerKey,
            unlock(target, kind: kind, by: activator)
        else { return false }
        activate(
            target, by: activator, togglesOpen: kind == .ordinaryDoor,
            defaultProcessingOnly: defaultProcessingOnly
        )
        guard kind == .item, bridge.isNonPlayerActor(activator) else { return true }
        return bridge.ports.inventory?
            .addItem(.reference(target), count: 1, to: activator) != nil
    }

    /// The use key's test for `BlockActivation`. A blocked target gets its `OnActivate`
    /// here, and the press ends.
    public func takesBlockedUse(of target: InteractionTarget) -> Bool {
        guard
            let key = bridge.ports.references?
                .referenceEntry(formID: target.interaction.reference)?.key,
            bridge.scriptState.isActivationBlocked(key)
        else { return false }
        activateOne(key, by: bridge.playerKey, togglesOpen: false)
        return true
    }

    /// An ordinary door opens or closes when its activate parent is activated.
    func opensAsChild(_ child: ReferenceKey) -> Bool {
        bridge.gameNatives.activationKind?(child) == .ordinaryDoor
            && bridge.lockState(for: child)?.isLocked != true
    }

    private func passesParentOnly(_ target: ReferenceKey, activator: ReferenceKey) -> Bool {
        guard bridge.placedReference(for: target)?.details.parentActivateOnly == true
        else { return true }
        return bridge.ports.references?.activateChildren(of: activator)
            .contains { $0.key == target } == true
    }

    /// A key in the activator's inventory unlocks a locked door. False without one.
    private func unlock(
        _ target: ReferenceKey, kind: PapyrusActivationKind?, by activator: ReferenceKey
    ) -> Bool {
        guard
            kind == .ordinaryDoor || kind == .loadDoor,
            var lock = bridge.lockState(for: target), lock.isLocked
        else { return true }
        guard
            let key = lock.key,
            let held = bridge.ports.inventory?.itemCount(key, in: activator), held > 0
        else { return false }
        lock.isLocked = false
        write(lock.erased, for: target)
        return true
    }
}
