// Snapshot and restore of `PapyrusInstanceState`, which the save writes as `PSCR`.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.Lifecycle {
    /// Every live instance's persisted state, sorted by `PapyrusInstanceKey`
    /// so the output is byte-deterministic input for a save encoder.
    ///
    /// `PapyrusValue.object` and `.array` snapshot as `.none` here; `callStates()` keeps
    /// them, and the scripts of magic effects, by what they stand for in the world.
    public func instanceStates() -> [PapyrusInstanceState] {
        world.instancesByKey.keys.sorted().compactMap { key in
            guard
                key.effectRun == nil,
                let handle = world.instancesByKey[key],
                let instance = world.runtime.instance(for: handle)
            else {
                return nil
            }
            return PapyrusInstanceState(
                key: key,
                activeState: instance.activeState,
                variables: instance.sortedVariableStates().map(Self.persistable),
                hasFiredOnInit: world.firedOnInit.contains(key)
            )
        }
    }

    /// Rebuilds instance state from a save. Tolerant by design: an unknown
    /// script name or variable name is skipped and counted, never a fault.
    /// Restoring into a fresh runtime that has attached no cell yet works —
    /// missing instances are created from the script library on demand — and
    /// the `OnInit`-fired set is repopulated from `hasFiredOnInit`.
    public func restore(instanceStates: [PapyrusInstanceState]) {
        var missing: [(number: Int, script: String)] = []
        for (index, state) in instanceStates.enumerated() where !restoreInstance(state) {
            if world.scriptAvailability(named: state.key.scriptName) == .missing {
                missing.append((index + 1, world.savedTypes.name(of: state.key.scriptName)))
            }
        }
        world.savedInstanceCount = instanceStates.count
        world.saveLog.instancesNotMade(missing)
    }

    /// Pending update-timer slots of every instance but those of magic effects, sorted
    /// by instance key then slot order, so the save's `PTMR` chunk is byte-deterministic.
    public func timerStates() -> [PapyrusTimerState] {
        world.updateTimers.states(
            for: Set(world.instancesByKey.keys.filter { $0.effectRun == nil }),
            stepSeconds: world.fixedStepSeconds
        )
    }

    /// Re-arms saved timer slots against the current clock. Tolerant by
    /// design: a state naming an instance this runtime does not hold is
    /// counted (`unknownSaveTimerTarget`), never a fault. Each restored slot
    /// re-anchors to now with its saved remaining delay, so the game-time
    /// difference between save and load never counts toward a timer.
    public func restore(timerStates: [PapyrusTimerState]) {
        for state in timerStates {
            guard world.instancesByKey[state.key] != nil else {
                world.skips.note(.unknownSaveTimerTarget)
                continue
            }
            world.updateTimers.restore(
                key: state.key,
                slot: state.slot,
                interval: state.interval,
                remaining: state.remaining
            )
        }
    }

    /// False when the script does not load.
    private func restoreInstance(_ state: PapyrusInstanceState) -> Bool {
        guard
            let handle = existingOrCreatedHandle(for: state.key),
            let instance = world.runtime.instance(for: handle)
        else {
            world.skips.note(.unknownSaveScript)
            return false
        }
        instance.activeState = state.activeState
        for variable in state.variables {
            world.restore(variable, in: instance)
        }
        if state.hasFiredOnInit {
            world.firedOnInit.insert(state.key)
        } else {
            world.firedOnInit.remove(state.key)
        }
        return true
    }

    private func existingOrCreatedHandle(
        for key: PapyrusInstanceKey
    ) -> PapyrusObjectHandle? {
        if let handle = world.instancesByKey[key] {
            return handle
        }
        guard
            let handle = attempt({ try world.runtime.makeInstance(scriptName: key.scriptName) })
        else {
            return nil
        }
        world.storeInstance(handle, for: key)
        return handle
    }

    private static func persistable(
        _ state: PapyrusVariableState
    ) -> PapyrusVariableState {
        switch state.value {
        case .object, .array:
            PapyrusVariableState(
                declaringScript: state.declaringScript,
                name: state.name,
                value: .none
            )
        default:
            state
        }
    }
}
