// The destruction natives over `DestructionProgress`: `DamageObject`, `SetDestroyed`,
// `ClearDestruction`, and `GetCurrentDestructionStage`, with `OnDestructionStageChanged`
// on a stage change. Signatures are from <https://ck.uesp.net/wiki/ObjectReference_Script>.
// See docs/skyrim/scripting/papyrus-destruction.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState
import simd

extension PapyrusNativeFunctions.DestructionNatives {
    static func installDestruction(into registry: inout PapyrusNativeRegistry) {
        // `DamageObject(float afDamage)`. An object with no `DEST` data takes no damage.
        scriptState("ObjectReference", "DamageObject", into: &registry) { call, bridge, key in
            guard let amount = float(call, at: 0), amount.isFinite else {
                return failure(call, "DamageObject needs a finite number")
            }
            bridge.referenceEvents.damageDestructible(key, amount: amount, forced: true)
            return .returned(.none)
        }
        // `SetDestroyed(bool abDestroyed = true)`.
        scriptState("ObjectReference", "SetDestroyed", into: &registry) { call, bridge, key in
            let progress = DestructionProgress.destroyed(
                boolean(call, at: 0, default: true),
                data: bridge.referenceEvents.destructibleData(of: key)
            )
            bridge.referenceEvents.storeDestruction(progress, of: key)
            return .returned(.none)
        }
        scriptState("ObjectReference", "ClearDestruction", into: &registry) { _, bridge, key in
            bridge.referenceEvents.storeDestruction(DestructionProgress(), of: key)
            return .returned(.none)
        }
        scriptState(
            "ObjectReference", "GetCurrentDestructionStage", into: &registry
        ) { _, bridge, key in
            .returned(.integer(Int32(bridge.referenceEvents.destruction(of: key).stage)))
        }
    }
}

extension PapyrusWorldStateBridge.ReferenceEvents {
    /// The `DEST` data of the reference's base, read in its plugin's space. Nil when it
    /// declares no stage, because the game makes such a reference not destructible.
    func destructibleData(of key: ReferenceKey) -> Destructible? {
        destructibleBase(of: key)?.data
    }

    private func destructibleBase(
        of key: ReferenceKey
    ) -> (base: ResolvedFormID, data: Destructible)? {
        guard
            let keywordStore = bridge.stores.keywordStore,
            let base = bridge.baseObject(of: key) else { return nil }
        let space = if case let .plugin(plugin, _) = key {
            plugin
        } else {
            FormIDResolver.loadOrderSpaceName
        }
        guard
            let resolved = keywordStore.resolvedID(base, fromPlugin: space),
            let data = keywordStore.destructible(of: resolved),
            data.makesReferenceDestructible
        else { return nil }
        return (resolved, data)
    }

    /// Damages `key` through its stages. A disabled or deleted reference takes none.
    /// The stages passed are queued for the session. False when it is not destructible.
    @discardableResult
    func damageDestructible(_ key: ReferenceKey, amount: Float, forced: Bool) -> Bool {
        guard let (base, data) = destructibleBase(of: key) else { return false }
        guard bridge.referenceState(for: key)?.isVisible != false else { return true }
        var progress = destruction(of: key)
        let passed = progress.apply(damage: amount, to: data, forced: forced)
        storeDestruction(progress, of: key)
        bridge.runState.damagedObjects.insert(key)
        guard !passed.isEmpty else { return true }
        queue(passed, of: key, base: base)
        return true
    }

    /// Moves an actor with `DEST` stages to the stages its Health reached, after a hit.
    /// True when it passed a stage.
    @discardableResult
    func reachActorStages(_ key: ReferenceKey, health: Float, baseHealth: Float) -> Bool {
        guard let (base, data) = destructibleBase(of: key) else { return false }
        var progress = destruction(of: key)
        let passed = progress.reach(health: health, baseHealth: baseHealth, data: data)
        storeDestruction(progress, of: key)
        guard !passed.isEmpty else { return false }
        queue(passed, of: key, base: base)
        return true
    }

    private func queue(_ passed: [Destructible.Stage], of key: ReferenceKey, base: ResolvedFormID) {
        if passed.contains(where: { $0.flags & DestructionProgress.disable != 0 }) {
            bridge.write(ReferenceEnableState.disabled.erased, for: key)
        }
        let resolve = { (id: FormID?) in
            id.flatMap { bridge.stores.keywordStore?.resolvedID($0, fromPlugin: base.plugin) }
                .map(ReferenceKey.init(resolved:))
        }
        var change = DestructionStageChange(
            reference: key,
            stages: passed.map { stage in
                DestructionStageChange.Stage(
                    model: stage.model?.path,
                    selfDamagePerSecond: Float(stage.selfDamagePerSecond),
                    explosion: resolve(stage.explosion), debris: resolve(stage.debris),
                    debrisCount: Int(stage.debrisCount)
                )
            }
        )
        change.modelDamageStage = modelDamageStage(of: key, base: base)
        if let bounds = bridge.stores.keywordStore?.bounds(of: base), !bounds.isEmpty {
            let low = SIMD3<Float>(bounds.minimum)
            let high = SIMD3<Float>(bounds.maximum)
            change.boundsCentre = (low + high) / 2
            change.boundRadius = simd_length(high - low) / 2
        }
        bridge.runState.destructionChanges.append(change)
    }

    /// The explosions ahead of `key`. None when it is not destructible or not visible.
    func outlook(of key: ReferenceKey) -> DestructionOutlook {
        guard
            let (base, data) = destructibleBase(of: key),
            bridge.referenceState(for: key)?.isVisible != false
        else { return DestructionOutlook(reference: key, selfDamagePerSecond: 0, blasts: []) }
        let progress = destruction(of: key)
        return DestructionOutlook(
            reference: key, selfDamagePerSecond: progress.selfDamagePerSecond(in: data),
            blasts: progress.stagesAhead(in: data).compactMap { ahead in
                ahead.stage.explosion.flatMap {
                    bridge.stores.keywordStore?.resolvedID($0, fromPlugin: base.plugin)
                }
                .map { .init(explosion: ReferenceKey(resolved: $0), damageLeft: ahead.damage) }
            }
        )
    }

    private func modelDamageStage(of key: ReferenceKey, base: ResolvedFormID) -> Int {
        let stages = bridge.stores.keywordStore?.destructible(of: base)?.stages ?? []
        let index = destruction(of: key).stage
        let reached = stages.lastIndex { Int($0.index) == index }.map { stages[...$0] } ?? []
        return Int(reached.last { $0.modelDamageStage != 0 }?.modelDamageStage ?? 0)
    }

    func destruction(of key: ReferenceKey) -> DestructionProgress {
        let state = bridge.scriptedState(of: key)
        return DestructionProgress(
            damage: state.value(ScriptedStateName.destructionDamage) ?? 0,
            stage: Int(state.value(ScriptedStateName.destructionStage) ?? 0),
            isDestroyed: state.flag(ScriptedStateName.destroyed) == true
        )
    }

    /// Stores `progress` and queues `OnDestructionStageChanged(aiOldStage,
    /// aiCurrentStage)` when the stage moved. An intact object keeps no state.
    func storeDestruction(_ progress: DestructionProgress, of key: ReferenceKey) {
        let old = destruction(of: key).stage
        bridge.updateScriptedState(of: key) { state in
            state.setValue(
                ScriptedStateName.destructionDamage,
                progress.damage > 0
                    ? progress.damage : nil
            )
            state.setValue(
                ScriptedStateName.destructionStage,
                progress.stage > 0
                    ? Float(progress.stage) : nil
            )
            state.setFlag(ScriptedStateName.destroyed, progress.isDestroyed ? true : nil)
        }
        guard old != progress.stage, let world = bridge.world else { return }
        _ = queueReferenceEvent(
            PapyrusEngineEvents.onDestructionStageChanged, on: key,
            [.integer(Int32(old)), .integer(Int32(progress.stage))], in: world
        )
    }
}
