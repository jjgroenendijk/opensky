// Activation: the record, the `OnActivate` events, and the `XAPR` children.

import Foundation
import OpenSkyActorsInterface
import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

extension PapyrusWorldStateBridge.Activations {
    /// Stores a component the VM holds. A spawn uses its own cell; quests, aliases and
    /// dialogue have none; placed state uses the reference's cell. Gameplay natives use
    /// their runtimes instead. Spellbook, enchantment, perk, faction, progress and
    /// crime kinds are refused.
    @discardableResult
    public func write(
        _ component: WorldStateComponentValue, for key: ReferenceKey
    ) -> Bool {
        switch component.kind {
        case .spawn:
            guard let spawn = component.value(as: ReferenceSpawnState.self) else { return false }
            return bridge.worldState.set(spawn, for: key, in: spawn.location)
        case .quest, .questAliases, .dialogue:
            return bridge.worldState.set(component.base, for: key)
        case .transform:
            if let transform = component.value(as: ReferenceTransformOverride.self) {
                bridge.scriptedMoves.noteWrite(of: transform, for: key)
            }
            let changed = bridge.worldState.set(
                component.base, for: key, in: bridge.cellLocation(of: key)
            )
            if
                bridge.isNonPlayerActor(key),
                let transform = component.value(as: ReferenceTransformOverride.self)
            {
                bridge.ports.actorAI?.placeScriptMoved(key, at: transform)
            }
            return changed
        case .enableState:
            // An ash pile follows its actor (docs/skyrim/world/cell-reset.md).
            let pileName = PapyrusNativeFunctions.ActorRulesNatives.ashPileName
            if let pile = bridge.scriptedState(of: key).form(pileName) {
                bridge.worldState.set(
                    component.base, for: pile, in: bridge.cellLocation(of: pile)
                )
            }
            return bridge.worldState.set(component.base, for: key, in: bridge.cellLocation(of: key))
        case .deletion:
            bridge.deletedReferences.note(key)
            return bridge.worldState.set(component.base, for: key, in: bridge.cellLocation(of: key))
        case .activation, .inventory,
             .actorValues, .death, .combat, .activeEffects, .lock, .actorCause:
            return bridge.worldState.set(component.base, for: key, in: bridge.cellLocation(of: key))
        default:
            return false
        }
    }

    /// The actor an `AttachAshPile` pile stands for; nil for anything else.
    public func ashPileOwner(of key: ReferenceKey) -> ReferenceKey? {
        bridge.scriptedState(of: key).form(PapyrusWorldStateBridge.ashPileOwnerName)
    }

    /// Records one activation, queues `OnActivate` on the target's scripts, and
    /// passes it to the target's `XAPR` activate children. Each reference is activated
    /// at most once per call, so a cycle ends. A target with blocked activation only gets
    /// its `OnActivate`. `defaultProcessingOnly` skips that event and that test, for the
    /// target alone. A pile hands the call to its dead actor.
    @discardableResult
    public func activate(
        _ target: ReferenceKey,
        by activator: ReferenceKey,
        togglesOpen: Bool,
        defaultProcessingOnly: Bool = false,
        reachesChildren: Bool = true,
        endsConcealment: Bool = true
    ) -> PapyrusActivationOutcome {
        let used = ashPileOwner(of: target) ?? target
        let isBlocked = !defaultProcessingOnly && isUseBlocked(used, for: activator)
        let outcome = activateOne(
            used, by: activator, togglesOpen: togglesOpen && !isBlocked && used == target,
            sendsEvent: !defaultProcessingOnly
        )
        guard !outcome.cappedByRecursion, !isBlocked else { return outcome }
        if endsConcealment {
            bridge.natives.magic.breakConcealment?(activator)
        }
        let queued = reachesChildren
            ? activateChildren(of: used == target ? [target] : [used, target], by: activator) : 0
        return PapyrusActivationOutcome(
            recorded: outcome.recorded, queuedEvents: outcome.queuedEvents + queued,
            cappedByRecursion: false
        )
    }

    /// Activates the children of `parents` and their children in turn. Each child gets its
    /// parent as the activator, or `activator` when the parent is an ash pile. A child with
    /// a delay waits for `advanceDelayedActivations`. Returns the events queued.
    func activateChildren(of parents: [ReferenceKey], by activator: ReferenceKey) -> Int {
        var queuedEvents = 0
        var visited = Set(parents)
        var waiting = parents.map { (key: $0, activator: activator) }
        while let (parent, source) = waiting.popLast() {
            let passed = ashPileOwner(of: parent) == nil ? parent : source
            for child in bridge.ports.references?.activateChildren(of: parent) ?? []
                where visited.insert(child.key).inserted
            {
                guard child.delay <= 0 else {
                    bridge.runState.delayedActivations.append(DelayedActivation(
                        child: child.key, parent: passed, remaining: child.delay
                    ))
                    continue
                }
                let used = ashPileOwner(of: child.key) ?? child.key
                guard !refusesUse(used, by: passed) else { continue }
                let isBlocked = isUseBlocked(used, for: passed)
                queuedEvents += activateOne(
                    used, by: passed, togglesOpen: !isBlocked && opens(used, by: passed)
                ).queuedEvents
                guard !isBlocked else { continue }
                if visited.insert(used).inserted {
                    waiting.append((used, passed))
                }
                waiting.append((child.key, passed))
            }
        }
        return queuedEvents
    }

    /// The recursion cap is consulted first: a refused activation writes no
    /// state either, so a script pair activating each other cannot keep
    /// incrementing `activationCount` forever.
    @discardableResult
    func activateOne(
        _ target: ReferenceKey,
        by activator: ReferenceKey,
        togglesOpen: Bool,
        sendsEvent: Bool = true
    ) -> PapyrusActivationOutcome {
        let queued = sendsEvent
            ? bridge.world?.activationRuns.queueOnActivate(target: target, activator: activator)
            ?? .none : .none
        guard !queued.cappedByRecursion else { return queued }
        let current = bridge.worldState.component(ReferenceActivationState.self, for: target)
            ?? bridge.referenceState(for: target)?.activation
            ?? .untouched
        let recorded = write(
            current.activated(
                by: activator, togglesOpen: togglesOpen && !staysAsItIs(target, current)
            ).erased,
            for: target
        )
        return PapyrusActivationOutcome(
            recorded: recorded,
            queuedEvents: queued.queuedEvents,
            cappedByRecursion: false
        )
    }

    /// The use of a load door writes its open state only to close one that stands open.
    private func staysAsItIs(
        _ target: ReferenceKey, _ current: ReferenceActivationState
    ) -> Bool {
        guard bridge.gameNatives.activationKind?(target) == .loadDoor else { return false }
        if let code = bridge.ports.objectAnimation?.openStateCode(of: target) {
            return code != PapyrusNativeFunctions.ReferenceStateNatives.openStateOpen
        }
        return !current.isOpen
    }

    /// `CellStreamer.onInteraction` subscriber: records one activation and queues one
    /// `OnActivate` per script. An unknown reference is dropped. A door-style `open` sets
    /// `togglesOpen`, which drives `ReferenceActivationState.isOpen`. The player's use of
    /// furniture skips the activate children.
    @discardableResult
    public func handleInteraction(_ event: InteractionEvent) -> PapyrusActivationOutcome {
        let interaction = event.target.interaction
        guard
            let entry = bridge.ports.references?.referenceEntry(formID: interaction.reference)
        else { return .none }
        return activate(
            entry.key,
            by: bridge.playerKey,
            togglesOpen: interaction.action == .open,
            defaultProcessingOnly: event.defaultProcessingOnly,
            reachesChildren: interaction.action != .use
        )
    }

    /// `CellStreamer.activationGate.refusals` subscriber: a press that the lock or the
    /// object's own use refuses still sends `OnActivate` and reaches the activate children.
    /// A blocked activation and a press on furniture skip the children.
    @discardableResult
    public func handleRefusal(_ event: ActivationRefusalEvent) -> PapyrusActivationOutcome {
        let reference = event.target.interaction.reference
        guard
            event.refusal.sendsActivate,
            let entry = bridge.ports.references?.referenceEntry(formID: reference)
        else { return .none }
        guard event.refusal != .blocked else {
            return activateOne(
                ashPileOwner(of: entry.key) ?? entry.key, by: bridge.playerKey, togglesOpen: false
            )
        }
        return activate(
            entry.key, by: bridge.playerKey, togglesOpen: false,
            defaultProcessingOnly: event.defaultProcessingOnly,
            reachesChildren: event.target.interaction.action != .use, endsConcealment: false
        )
    }
}
