// The silent side of a blend: the nodes that only the old state has raise and hear nothing
// while it fades out, and the machines among them send their exit events when the fade
// starts. Rules: docs/skyrim/animation/behavior-state-machines.md#events-during-a-crossfade.

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// Whether the node at `target` takes no part in events.
    func isSilenced(_ target: HKXPointerTarget) -> Bool {
        nodeMemory.isSilenced || machineMemory.silenced.contains(target)
    }

    /// Whether events of the graph that refers to this one reach it.
    var hearsEvents: Bool {
        isActive && !nodeMemory.isSilenced
    }
}

nonisolated extension BehaviorGraphInstance.StateMachines {
    /// The side that the transition's effect silences; nil for a cut, which has no effect.
    func silentSide(for info: HKBStateMachineTransitionInfo) -> BehaviorSilentSide? {
        info.transition
            .flatMap { graph.object(at: $0, as: HKBBlendingTransitionEffect.self) }
            .flatMap { BehaviorSilentSide(eventMode: $0.eventMode) }
    }

    /// Silences one side of the move to `stateId`. The old side is the state with every blend
    /// it is part of. A node that both sides have keeps its events.
    func silence(
        _ side: BehaviorSilentSide?, movingTo stateId: Int,
        in state: inout BehaviorMachineState, machine: HKBStateMachine
    ) {
        let new = subtree(ofState: stateId, machine: machine)
        guard stateId != state.currentStateId, let side else {
            state.silenced.subtract(new)
            return
        }
        var old = subtree(ofState: state.currentStateId, machine: machine)
        var running = state.transition.map { [$0] } ?? []
        while let blend = running.popLast() {
            old.formUnion(subtree(ofState: blend.fromStateId, machine: machine))
            running += blend.interrupted
        }
        let (quiet, heard) = side == .from ? (old, new) : (new, old)
        state.silenced = withoutSharedFiles(quiet.subtracting(heard), heard: heard)
    }

    /// A file that both sides refer to runs once, for both.
    private func withoutSharedFiles(
        _ quiet: Set<HKXPointerTarget>, heard: Set<HKXPointerTarget>
    ) -> Set<HKXPointerTarget> {
        let files = Set(heard.compactMap(referencedFile))
        guard !files.isEmpty else { return quiet }
        return quiet.filter { referencedFile(at: $0).map(files.contains) != true }
    }

    private func referencedFile(at target: HKXPointerTarget) -> String? {
        graph.object(at: target, as: HKBBehaviorReferenceGenerator.self)?.behaviorName
            .map(BehaviorGraphInstance.ChildGraphs.referenceKey)
    }

    /// Sends the exit events of the machines that run only in the state being left.
    func sendInnerExits(ofState stateId: Int, keeping nextId: Int, machine: HKBStateMachine) {
        guard stateId != nextId else { return }
        let next = subtree(ofState: nextId, machine: machine)
        let left = subtree(ofState: stateId, machine: machine).subtracting(next)
        for target in withoutSharedFiles(left, heard: next)
            .filter({ graph.nodeStates[$0] != nil })
            .sorted(by: BehaviorGraphInstance.isOrderedBefore)
        {
            graph.sendExit(ofNodeAt: target, to: graph)
        }
    }
}

nonisolated extension BehaviorGraphInstance {
    /// Raises the exit events of the machine at `target`, or of every machine of the file it
    /// refers to, on `listener`.
    private func sendExit(ofNodeAt target: HKXPointerTarget, to listener: BehaviorGraphInstance) {
        if let machine = object(at: target, as: HKBStateMachine.self) {
            sendExit(of: machine, at: target, to: listener)
        } else if
            let name = object(at: target, as: HKBBehaviorReferenceGenerator.self)?.behaviorName,
            let child = childGraphs.referencedGraph(named: name), child.hearsEvents
        {
            for inner in child.reachedThisUpdate.sorted(by: Self.isOrderedBefore) {
                child.sendExit(ofNodeAt: inner, to: listener)
            }
        }
    }

    private func sendExit(
        of machine: HKBStateMachine, at target: HKXPointerTarget, to listener: BehaviorGraphInstance
    ) {
        guard
            var state = machineMemory.machineStates[target], state.isEntered, !state.hasSentExit
        else { return }
        state.hasSentExit = true
        machineMemory.machineStates[target] = state
        for event in stateMachines.exitEvents(of: state.currentStateId, machine: machine) {
            listener.hear(event, from: self)
        }
    }

    /// Queues an event of a graph below this one, by name.
    private func hear(_ event: HKBEventProperty, from source: BehaviorGraphInstance) {
        guard let name = source.events.name(at: event.id) else { return }
        if !events.raise(named: name, payload: source.payload(at: event.payload)) {
            unboundEvents.append(name)
        }
    }
}
