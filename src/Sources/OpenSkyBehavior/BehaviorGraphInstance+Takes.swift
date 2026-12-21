// Whether a graph takes an event the game sends now: the game hands the event to the active
// nodes at once (docs/skyrim/animation/paired-animations.md#ending-a-pair).

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// True when a state machine the last update ran, here or in a running referenced graph,
    /// has an enabled transition on the event from its current state or as a wildcard. A
    /// transition's conditions are not tested.
    public func wouldTakeEvent(named name: String) -> Bool {
        if let id = events.index(of: name) {
            let machines = StateMachines(graph: self)
            for target in reachedThisUpdate {
                guard
                    let machine = object(at: target, as: HKBStateMachine.self),
                    let state = machineMemory.machineStates[target], state.isEntered
                else { continue }
                let own = machines.stateInfo(of: machine, id: state.currentStateId)?.info
                    .transitions
                let arrays = [own, machine.wildcardTransitions].compactMap(\.self)
                    .compactMap { object(at: $0, as: HKBStateMachineTransitionInfoArray.self) }
                if arrays.contains(where: { array in
                    array.transitions.contains {
                        $0.eventId == id && $0.flags & BehaviorTransitionFlag.disabled == 0
                    }
                }) {
                    return true
                }
            }
        }
        return referencedGraphs.values.contains {
            $0?.isActive == true && $0?.wouldTakeEvent(named: name) == true
        }
    }
}
