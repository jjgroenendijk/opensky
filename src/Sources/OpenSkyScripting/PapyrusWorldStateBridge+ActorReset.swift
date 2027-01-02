// Papyrus `Reset` on an actor. See docs/opensky/scripting/papyrus-actor-natives.md#reset.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge {
    /// A cell reset of `actor` disables and deletes its ash pile. Papyrus `Reset` keeps the
    /// pile and its link (docs/skyrim/world/cell-reset.md#a-script-reset-of-one-actor).
    public func removeAshPile(of actor: ReferenceKey) {
        let name = PapyrusNativeFunctions.ActorRulesNatives.ashPileName
        guard let pile = scriptedState(of: actor).form(name) else { return }
        updateScriptedState(of: actor) { $0.setForm(name, nil) }
        updateScriptedState(of: pile) { $0.setForm(Self.ashPileOwnerName, nil) }
        write(ReferenceEnableState.disabled.erased, for: pile)
        write(ReferenceDeletionState.deleted.erased, for: pile)
    }
}

extension PapyrusWorldStateBridge {
    public func respawnActor(_ key: ReferenceKey) {
        actorValues.respawnActor(key)
    }

    public func finishWaitingReset(_ key: ReferenceKey) {
        actorValues.finishWaitingReset(key)
    }

    /// Fades a loaded actor out over `seconds`, runs `finish`, and fades it in again. False,
    /// without the call of `finish`, for an actor that is not loaded.
    public func fadeBodyOut(
        _ key: ReferenceKey, seconds: Float, finish: @escaping () -> Void
    ) -> Bool {
        natives.actor.fadeOutBody?(key, seconds, finish) ?? false
    }

    /// Drops the `finish` of an actor that fades out, and fades it in again.
    public func fadeBodyBackIn(_ key: ReferenceKey) {
        natives.actor.fadeBodyBackIn?(key)
    }
}

extension PapyrusWorldStateBridge {
    /// Nil when no record of the actor's base is known. The base an actor uses now decides,
    /// and a temporary base is never Unique.
    public func isUnique(_ key: ReferenceKey) -> Bool? {
        guard let base = baseObject(of: key), let flags = menus?.recordFlags(ofBase: base)
        else { return nil }
        return flags.contains(.unique) && leveledBase(of: key) == nil
    }

    /// `GetDeadCount` counts the dead, so a resurrection itself takes one death away. Only a
    /// Unique base loses one death, also when the actor lived; any other base loses none
    /// (docs/skyrim/world/cell-reset.md).
    public func countResurrection(of key: ReferenceKey, wasDead: Bool) {
        if scriptedState(of: key).flag(ScriptedStateName.deathHandled) != nil {
            updateScriptedState(of: key) { $0.setFlag(ScriptedStateName.deathHandled, nil) }
        }
        guard let isUnique = isUnique(key) else { return }
        let change: Float = (wasDead ? 1 : 0) - (isUnique ? 1 : 0)
        guard change != 0 else { return }
        let name = ScriptedStateName.deadCountChange
        updateScriptedState(of: key) { state in
            let total = (state.value(name) ?? 0) + change
            state.setValue(name, total == 0 ? nil : total)
        }
    }
}

extension PapyrusWorldStateBridge {
    /// Notes in the world state how far each body with a waiting `Reset` has faded, for a save.
    public func storeWaitingResets() {
        let shares = natives.actor.fadedShares?() ?? [:]
        for (key, share) in shares.sorted(by: { $0.key < $1.key })
            where scriptedState(of: key).value(ActorValueCalls.waitingReset) != nil
        {
            updateScriptedState(of: key) { $0.setValue(ActorValueCalls.waitingReset, share) }
        }
    }

    /// Goes on with the fades of the save that was loaded, and drops those of the session.
    public func resumeWaitingResets() {
        var shares: [ReferenceKey: Float] = [:]
        for key in worldState.sortedDirtyKeys() {
            shares[key] = scriptedState(of: key).value(ActorValueCalls.waitingReset)
        }
        natives.actor.replaceFades?(shares)
        resumeFades()
        deletedReferences.collect()
    }
}

extension PapyrusWorldStateBridge.ActorValueCalls {
    /// The share of the fade that is over, while a `Reset` waits for it.
    static let waitingReset = "waitingReset"

    /// Gives an actor its first state back and moves it to its editor place, or to `target`.
    /// The respawn flags, the encounter zone and quest items are not read. A loaded dead body
    /// that goes to a target fades out first, and the script does not wait for it.
    func resetActor(_ key: ReferenceKey, to target: ReferenceKey?) {
        if let target, isDead(key) {
            let fades = bridge.natives.actor.fadeOutBody?(key, BodyFades.seconds) { [weak bridge] in
                bridge?.actorValues.resetNow(key, to: target)
            }
            if fades == true {
                bridge.updateScriptedState(of: key) { $0.setValue(Self.waitingReset, 0) }
                return
            }
        }
        if target == nil {
            bridge.natives.actor.fadeBodyBackIn?(key)
        }
        resetNow(key, to: target)
    }

    func isDead(_ key: ReferenceKey) -> Bool {
        bridge.worldState.component(ActorDeathState.self, for: key)?.isDead
            ?? (bridge.ports.references?.referenceEntry(key: key)?.placedActor?.startsDead == true)
    }

    /// A dead actor outside the loaded area comes back by time, where its body lies. Its
    /// scripts do not start again (docs/skyrim/actors/timed-respawn.md#what-comes-back).
    func respawnActor(_ key: ReferenceKey) {
        reviveWhereItLies(key)
    }

    private func reviveWhereItLies(_ key: ReferenceKey) {
        let death = bridge.worldState.component(ActorDeathState.self, for: key)
        bridge.countResurrection(of: key, wasDead: death?.isDead == true)
        if
            let rest = death?.restingTransform,
            var transform = bridge.placement(of: key)?.state.transform
        {
            transform.placement = PlacedReference.Placement(
                position: rest.position, rotation: transform.rotation
            )
            bridge.write(transform.erased, for: key)
        }
        reviveForReset(key)
    }

    /// The end of a fade that a load took over: the target is not in the save, so the actor
    /// lives again where its body lies (docs/skyrim/world/cell-reset.md).
    func finishWaitingReset(_ key: ReferenceKey) {
        endWaiting(key)
        let entry = bridge.ports.references?.referenceEntry(key: key)
            ?? bridge.ports.references?.pluginPlacement(of: key)?.entry
        if entry?.placedActor?.startsDead != true {
            reviveWhereItLies(key)
        }
    }

    private func endWaiting(_ key: ReferenceKey) {
        guard bridge.scriptedState(of: key).value(Self.waitingReset) != nil else { return }
        bridge.updateScriptedState(of: key) { $0.setValue(Self.waitingReset, nil) }
    }

    private func resetNow(_ key: ReferenceKey, to target: ReferenceKey?) {
        endWaiting(key)
        let store = bridge.worldState
        let plugin = bridge.ports.references?.pluginPlacement(of: key)
        let entry = bridge.ports.references?.referenceEntry(key: key) ?? plugin?.entry
        let staysDead = entry?.placedActor?.startsDead == true
        let death = store.component(ActorDeathState.self, for: key)
        let isDead = death?.isDead ?? staysDead
        if target == nil || !isDead {
            store.endLeveledRoll(of: key)
        }
        if staysDead {
            liftBody(of: key, death: death)
        } else {
            bridge.countResurrection(of: key, wasDead: death?.isDead == true)
            reviveForReset(key)
        }
        if let target {
            move(key, to: target, changesCell: isDead)
        } else if let plugin {
            returnToEditorPlace(key, plugin)
        }
    }

    /// A body that stays dead lies where its actor stands after the move.
    private func liftBody(of key: ReferenceKey, death: ActorDeathState?) {
        bridge.natives.actor.ragdollRuntime?()?.removeRagdoll(key)
        guard var death, death.isDead else { return }
        death.restingTransform = nil
        death.severedHeadRest = nil
        bridge.write(death.erased, for: key)
    }

    /// Heals only Health, and builds the inventory again from the record. A living actor
    /// goes through it too, and its fight goes on. The enable state stays.
    private func reviveForReset(_ key: ReferenceKey) {
        let store = bridge.worldState
        bridge.natives.actor.forgetCrimes?(key)
        bridge.natives.actor.ragdollRuntime?()?.removeRagdoll(key)
        dispelForReset(key)
        if let holder = actorHolder(for: key) {
            bridge.natives.magic.carriedSpells?()?.startRecordSpells(on: holder)
        }
        if var level = bridge.placement(of: key)?.state.transform, level.tilt != .zero {
            level.tilt = .zero
            bridge.write(level.erased, for: key)
        }
        for kind in [WorldStateComponentKind.death, .deletion, .combat, .inventory, .itemCopies] {
            store.reset(kind, for: key)
        }
        if bridge.scriptedState(of: key).flag(ScriptedStateName.attackedOnSight) != nil {
            bridge.updateScriptedState(of: key) {
                $0.setFlag(ScriptedStateName.attackedOnSight, nil)
            }
        }
        bridge.natives.actor.inventoryWasReset?(key)
        if
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key)
        {
            values.set(.health, to: values.maximums(of: holder)[.health], on: holder)
        }
        bridge.recordReads.checkLocation(afterRevivalOf: key)
    }

    private func dispelForReset(_ key: ReferenceKey) {
        guard let holder = actorHolder(for: key) else { return }
        let spells = bridge.natives.magic.casterRuntime?()?.spellbookAccess.spells
        _ = bridge.natives.magic.dispelEffects?(holder) { effect in
            switch effect.source.kind {
            case .potion, .ingredient, .enchantment: !effect.isConstant
            case .spell: PapyrusWorldStateBridge.SpellEffects.isDispellable(effect, spells: spells)
            case .perk, .ability, .equipAbility: false
            }
        }
    }

    /// Only a persistent actor goes back to an editor cell that is not loaded.
    private func returnToEditorPlace(_ key: ReferenceKey, _ plugin: PluginPlacement) {
        guard
            plugin.entry.isPersistent || bridge.world?.attachedByCell[plugin.home] != nil,
            let place = plugin.entry.placedActor?.placement,
            let current = bridge.placement(of: key)
        else { return }
        put(key, at: place, from: current.state.transform)
        if current.location != plugin.home || current.worldspace != plugin.worldspace {
            bridge.relocate(key, to: plugin.home, worldspace: plugin.worldspace)
        }
    }

    /// The rotation stays. A living actor also keeps its cell, so a target in another cell
    /// gives a wrong place, as in the game.
    private func move(_ key: ReferenceKey, to target: ReferenceKey, changesCell: Bool) {
        guard
            let goal = bridge.placement(of: target),
            let current = bridge.placement(of: key)
        else { return }
        let transform = current.state.transform
        let place = PlacedReference.Placement(
            position: goal.state.transform.position, rotation: transform.rotation
        )
        put(key, at: place, from: transform)
        guard
            changesCell, let location = goal.location,
            location != current.location || goal.worldspace != current.worldspace
        else { return }
        bridge.relocate(key, to: location, worldspace: goal.worldspace)
    }

    private func put(
        _ key: ReferenceKey, at place: PlacedReference.Placement,
        from current: ReferenceTransformOverride
    ) {
        bridge.write(
            bridge.scriptMovedTransform(key, to: place, previous: current).erased, for: key
        )
    }
}
