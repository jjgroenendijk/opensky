// `Activate` from a script: what a use of the target by that activator does.
// See docs/skyrim/scripting/papyrus-activation.md#world-natives.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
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
        if let actor = ashPileOwner(of: target) {
            let used = scriptActivate(
                actor, by: activator, defaultProcessingOnly: defaultProcessingOnly
            )
            _ = activateChildren(of: [target], by: activator)
            return used
        }
        guard !refusesUse(target, by: activator) else { return false }
        if
            activator == bridge.playerKey,
            let used = bridge.gameNatives.playerActivate?(target, defaultProcessingOnly)
        {
            return used
        }
        return activateWithoutPress(
            target, by: activator, defaultProcessingOnly: defaultProcessingOnly
        )
    }

    /// The event, the block, the children, then the target's own action with its lock.
    private func activateWithoutPress(
        _ target: ReferenceKey, by activator: ReferenceKey, defaultProcessingOnly: Bool
    ) -> Bool {
        let kind = bridge.gameNatives.activationKind?(target) ?? .other
        if kind == .fixed || (!defaultProcessingOnly && isUseBlocked(target, for: activator)) {
            activateOne(
                target, by: activator, togglesOpen: false, sendsEvent: !defaultProcessingOnly
            )
            return false
        }
        let isLocked = holdsLock(target, kind: kind, for: activator)
        let outcome = activate(
            target, by: activator, togglesOpen: kind == .ordinaryDoor && !isLocked,
            defaultProcessingOnly: defaultProcessingOnly,
            reachesChildren: kind != .furniture || activator != bridge.playerKey,
            endsConcealment: false
        )
        guard !outcome.cappedByRecursion else { return false }
        guard !isLocked else {
            // An opened lock starts a new, normal activation, so the flag is lost.
            return unlock(target, by: activator)
                && scriptActivate(target, by: activator, defaultProcessingOnly: false)
        }
        let used = ownUse(of: target, kind: kind, by: activator)
        if used {
            bridge.natives.magic.breakConcealment?(activator)
        }
        return used
    }

    /// The target's own action, except an ordinary door's, which its activation state holds.
    private func ownUse(
        of target: ReferenceKey, kind: PapyrusActivationKind, by activator: ReferenceKey
    ) -> Bool {
        switch kind {
        case .fixed, .fixedLight: return false
        case .furniture: return activator == bridge.playerKey
        case .ordinaryDoor, .container, .other: return true
        case .item:
            guard bridge.isNonPlayerActor(activator) else { return true }
            return bridge.ports.inventory?
                .addItem(.reference(target), count: 1, to: activator) != nil
        case .loadDoor:
            guard bridge.isNonPlayerActor(activator) else { return true }
            // The game answers false for a loaded actor, although it goes through.
            let isLoaded = bridge.cellLocation(of: activator) != nil
            return sendThrough(target, actor: activator) && !isLoaded
        }
    }

    /// Puts `actor` on the arrival marker of a load door, as `MoveTo` would. False for a
    /// door whose far side is unknown.
    private func sendThrough(_ door: ReferenceKey, actor: ReferenceKey) -> Bool {
        guard
            let destination = bridge.placedReference(for: door)?.teleportDestination,
            let far = bridge.referenceKey(forFormID: destination.door).flatMap(bridge.placement),
            let current = bridge.placement(of: actor), let farLocation = far.location
        else { return false }
        let marker = destination.placement
        let location: CellSceneLocation = switch farLocation {
        case .interior: farLocation
        case .exterior: .exterior(CellCoordinate(containing: marker.position))
        }
        bridge.write(
            bridge.scriptMovedTransform(
                actor,
                to: PlacedReference.Placement(
                    position: marker.position, rotation: SIMD3(0, 0, marker.rotation.z)
                ),
                previous: current.state.transform
            ).erased,
            for: actor
        )
        if location != current.location || far.worldspace != current.worldspace {
            bridge.relocate(actor, to: location, worldspace: far.worldspace)
        }
        return true
    }

    /// The tests of a use-key press before the target's own action. True ends the press. A
    /// blocked target gets its `OnActivate` here.
    public func refusesPress(
        of target: InteractionTarget, defaultProcessingOnly: Bool
    ) -> Bool {
        guard
            let key = bridge.ports.references?
                .referenceEntry(formID: target.interaction.reference)?.key
        else { return false }
        let used = ashPileOwner(of: key) ?? key
        guard !refusesUse(used, by: bridge.playerKey) else { return true }
        guard
            !defaultProcessingOnly,
            isUseBlocked(used, for: bridge.playerKey) else { return false }
        activateOne(used, by: bridge.playerKey, togglesOpen: false)
        return true
    }

    /// The tests before `OnActivate`: destroyed, no name, inaccessible, parents only.
    func refusesUse(_ target: ReferenceKey, by activator: ReferenceKey) -> Bool {
        if
            !bridge.isNonPlayerActor(target),
            bridge.scriptedState(of: target).flag(ScriptedStateName.destroyed) == true
        {
            return true
        }
        let kind = bridge.gameNatives.activationKind?(target)
        let isDoor = kind == .ordinaryDoor || kind == .loadDoor
        if
            isDoor || activator == bridge.playerKey,
            bridge.gameNatives.isNameless?(target) == true
        {
            return true
        }
        let placed = bridge.placedReference(for: target)
        if isDoor, placed?.isInaccessible == true {
            return true
        }
        guard placed?.details.parentActivateOnly == true else { return false }
        return bridge.ports.references?.activateChildren(of: activator)
            .contains { $0.key == target } != true
    }

    /// The block does not hold the player in the furniture that the player uses.
    func isUseBlocked(_ target: ReferenceKey, for activator: ReferenceKey) -> Bool {
        guard bridge.scriptState.isActivationBlocked(target) else { return false }
        return activator != bridge.playerKey
            || bridge.ports.furniture?.isPlayerUsing(target) != true
    }

    /// An ordinary door opens or closes when `activator` uses it.
    func opens(_ target: ReferenceKey, by activator: ReferenceKey) -> Bool {
        bridge.gameNatives.activationKind?(target) == .ordinaryDoor
            && !holdsLock(target, kind: .ordinaryDoor, for: activator)
    }

    /// Only an actor is asked for the lock, so an activate parent opens a locked door.
    private func holdsLock(
        _ target: ReferenceKey, kind: PapyrusActivationKind, for activator: ReferenceKey
    ) -> Bool {
        guard activator == bridge.playerKey || bridge.isNonPlayerActor(activator) else {
            return false
        }
        switch kind {
        case .ordinaryDoor, .loadDoor, .container:
            return bridge.lockState(for: target)?.isLocked == true
        case .item, .furniture, .fixed, .fixedLight, .other: return false
        }
    }

    /// A key in the activator's inventory unlocks the lock. False without one.
    private func unlock(_ target: ReferenceKey, by activator: ReferenceKey) -> Bool {
        guard
            var lock = bridge.lockState(for: target), let key = lock.key,
            let held = bridge.ports.inventory?.itemCount(key, in: activator), held > 0
        else { return false }
        lock.isLocked = false
        write(lock.erased, for: target)
        return true
    }
}
