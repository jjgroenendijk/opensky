// Whether a running graph takes an event. The game hands an event to the active nodes first:
// an idle asks before it sends one (docs/skyrim/animation/paired-animations.md#ending-a-pair),
// and the global wildcards wait for the answer
// (docs/skyrim/animation/behavior-state-machines.md#global-wildcards).

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// True when a state machine the last update ran, here or in a running referenced graph,
    /// has an enabled transition on the event from its current state or as a wildcard. A
    /// transition's conditions are not tested.
    public func wouldTakeEvent(named name: String) -> Bool {
        hasActiveTransition(on: name) { _, _, info in
            info.flags & BehaviorTransitionFlag.disabled == 0
        }
    }

    /// Whether an active node takes the event in this update, its condition included.
    func isEventTaken(_ name: String) -> Bool {
        hasActiveTransition(on: name) { $0.takes($2, in: $1) }
    }

    /// Whether a machine the last update ran, here or in a running referenced graph, holds a
    /// transition on the event that `matches` accepts.
    private func hasActiveTransition(
        on name: String,
        where matches: (
            StateMachines, BehaviorRunningMachine, HKBStateMachineTransitionInfo
        ) -> Bool
    ) -> Bool {
        if let id = events.index(of: name) {
            let machines = StateMachines(graph: self)
            for target in reachedThisUpdate where !isSilenced(target) {
                guard
                    let machine = object(at: target, as: HKBStateMachine.self),
                    let state = machineMemory.machineStates[target], state.isEntered
                else { continue }
                let running = BehaviorRunningMachine(machine: machine, state: state)
                let own = machines.stateInfo(of: machine, id: state.currentStateId)?.info
                    .transitions
                let arrays = [own, machine.wildcardTransitions].compactMap(\.self)
                    .compactMap { object(at: $0, as: HKBStateMachineTransitionInfoArray.self) }
                if machine.movesOnItsOwn(event: id) || arrays.contains(where: { array in
                    array.transitions.contains {
                        $0.eventId == id && matches(machines, running, $0)
                    }
                }) {
                    return true
                }
            }
        }
        return referencedGraphs.values.contains {
            $0?.hearsEvents == true && $0?.hasActiveTransition(on: name, where: matches) == true
        }
    }
}

/// A state machine the last update ran, with where it stands.
nonisolated struct BehaviorRunningMachine {
    let machine: HKBStateMachine
    let state: BehaviorMachineState
}

nonisolated extension BehaviorGraphInstance.StateMachines {
    /// Whether the machine starts this transition when its event arrives.
    fileprivate func takes(
        _ info: HKBStateMachineTransitionInfo, in running: BehaviorRunningMachine
    ) -> Bool {
        if let transition = running.state.transition, transition.refuses(info) {
            return false
        }
        return isOpenToFire(info, machine: running.machine, state: running.state)
    }
}
