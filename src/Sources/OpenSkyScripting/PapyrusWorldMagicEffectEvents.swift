// Magic effect events from the world-state journal: every active-effect write since the
// last frame, diffed old against new by application number. A script lives only while its
// effect acts, so sleep ends it and a wake starts a new one. See
// docs/opensky/scripting/papyrus-magic-effects.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.EffectEvents {
    /// Queues `OnMagicEffectApply` on the target's scripts, and starts and finishes the
    /// effects' own scripts, for the active-effect writes since the last call. The first
    /// call only sets the cursor. Returns how many effects began or stopped
    /// acting.
    @discardableResult
    public func queueMagicEffectEvents() -> Int {
        let next = bridge.worldState.nextJournalSequence
        defer { bridge.runState.effectJournalCursor = next }
        guard
            let cursor = bridge.runState.effectJournalCursor, cursor < next,
            let world = bridge.world else { return 0 }
        var changed = 0
        for entry in bridge.worldState.journalEntries(since: cursor)
            where entry.kind == .activeEffects
        {
            let oldState = Self.state(in: entry.oldValue)
            let newState = Self.state(in: entry.newValue)
            let (old, new) = (oldState.effects, newState.effects)
            let (wasActing, isActing) = (oldState.acting, newState.acting)
            let oldSequences = Set(old.map(\.sequence))
            let actedBefore = Set(wasActing.map(\.sequence))
            let actsNow = Set(isActing.map(\.sequence))
            for effect in new where !oldSequences.contains(effect.sequence) {
                queueMagicEffectApply(effect, on: entry.key, in: world)
            }
            for effect in isActing where !actedBefore.contains(effect.sequence) {
                startScripts(of: effect, on: entry.key, in: world, announces: true)
                changed += 1
            }
            // A hit of a held spell renews its effect, which only this event reports.
            let renewals = Dictionary(uniqueKeysWithValues: old.map {
                ($0.sequence, $0.held?.renewals ?? 0)
            })
            for effect in new where effect.held?.renewals ?? 0 > renewals[effect.sequence] ?? 0 {
                queueMagicEffectApply(effect, on: entry.key, in: world)
            }
            for effect in wasActing where !actsNow.contains(effect.sequence) {
                world.activeEffects.finishEffectScripts(PapyrusActiveEffectID(
                    target: entry.key, sequence: effect.sequence
                ))
                changed += 1
            }
        }
        return changed
    }

    /// Starts the next read at the journal's end, so a load is not read as new effects.
    /// The effects the save brought back get their script instances again, quietly, so
    /// their end still sends `OnEffectFinish`, with the variables and state of the save.
    public func skipMagicEffectJournal() {
        bridge.runState.effectJournalCursor = bridge.worldState.nextJournalSequence
        guard let world = bridge.world else { return }
        for key in bridge.worldState.sortedDirtyKeys() {
            let effects = bridge.worldState.component(ActiveEffectState.self, for: key)?
                .acting ?? []
            for effect in effects {
                let id = PapyrusActiveEffectID(target: key, sequence: effect.sequence)
                if world.effectScripts.runs[id] == nil {
                    startScripts(of: effect, on: key, in: world, announces: false)
                } else {
                    world.activeEffects.restoreRunningEffectScripts(of: id)
                }
            }
        }
    }

    private static func state(in value: WorldStateComponentValue?) -> ActiveEffectState {
        value.flatMap(ActiveEffectState.init(erased:)) ?? ActiveEffectState()
    }

    private func startScripts(
        of effect: ActiveEffect, on target: ReferenceKey, in world: PapyrusWorldRuntime,
        announces: Bool
    ) {
        guard
            let store = bridge.stores.magicEffectStore,
            let record = store.effect(key: effect.effect),
            !record.effect.scriptData.scripts.isEmpty
        else { return }
        let resolver = store.sourceResolver(of: record)
            ?? bridge.formIDResolver
            ?? FormIDResolver(pluginName: record.sourcePlugin, masters: [])
        world.activeEffects.startEffectScripts(
            PapyrusActiveEffectRun(
                id: PapyrusActiveEffectID(target: target, sequence: effect.sequence),
                effect: effect.effect,
                caster: effect.caster
            ),
            scripts: record.effect.scriptData.scripts,
            formIDResolver: resolver,
            announces: announces
        )
    }

    /// `OnMagicEffectApply(ObjectReference akCaster, MagicEffect akEffect)` on the
    /// target's own scripts (<https://ck.uesp.net/wiki/OnMagicEffectApply_-_ObjectReference>).
    private func queueMagicEffectApply(
        _ effect: ActiveEffect, on target: ReferenceKey, in world: PapyrusWorldRuntime
    ) {
        let name = PapyrusEngineEvents.onMagicEffectApply
        let arguments: [PapyrusValue] = [
            effect.caster.map { .object(world.objectHandle(for: $0)) } ?? .none,
            .object(world.objectHandle(for: effect.effect))
        ]
        for key in world.instanceKeys(on: target) where world.scriptEvents.handlesEvent(
            name,
            key: key
        ) {
            world.enqueue(PapyrusScriptEvent(target: key, functionName: name, arguments: arguments))
        }
    }
}
