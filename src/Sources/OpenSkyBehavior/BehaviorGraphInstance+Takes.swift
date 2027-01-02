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
        activeTransition(on: name) { _, _, info in
            info.flags & BehaviorTransitionFlag.disabled == 0
        } != nil
    }

    /// Whether an active node takes the event in this update, its condition included.
    func isEventTaken(_ name: String) -> Bool {
        openTransition(on: name) != nil
    }

    /// What an active node does with the event in this update.
    func openTransition(on name: String) -> BehaviorActiveTransition? {
        activeTransition(on: name) { $0.takes($2, in: $1) }
    }

    /// The first transition on the event that `matches` accepts, in a machine the last update
    /// ran, here or in a running referenced graph.
    private func activeTransition(
        on name: String,
        where matches: (
            StateMachines, BehaviorRunningMachine, HKBStateMachineTransitionInfo
        ) -> Bool
    ) -> BehaviorActiveTransition? {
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
                let info = arrays.flatMap(\.transitions).first {
                    $0.eventId == id && matches(machines, running, $0)
                }
                if info != nil || machine.movesOnItsOwn(event: id) {
                    return BehaviorActiveTransition(graph: self, machine: machine, info: info)
                }
            }
        }
        for case let graph? in referencedGraphs.values where graph.hearsEvents {
            if let active = graph.activeTransition(on: name, where: matches) { return active }
        }
        return nil
    }
}

/// A transition an active machine starts on an event.
nonisolated struct BehaviorActiveTransition {
    let graph: BehaviorGraphInstance
    let machine: HKBStateMachine
    /// Nil when the machine moves on the event by its own rule, such as to the next state.
    let info: HKBStateMachineTransitionInfo?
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
