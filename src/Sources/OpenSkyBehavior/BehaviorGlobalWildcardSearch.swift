// What an event does that no active node takes: the global wildcards of inactive machines set
// the start states on their path, and the first active machine above enters its state again.
// Rules: docs/skyrim/animation/behavior-state-machines.md#global-wildcards.

import OpenSkyFormatsAnimation

/// The start state a global wildcard's path gave an inactive machine, used once.
nonisolated struct BehaviorNextStartState: Equatable {
    let stateId: Int
    /// The state the wildcard names for the machine inside its target.
    var nestedStateId: Int?
}

/// A global wildcard as the active machine at the top of its path takes it.
nonisolated struct BehaviorGlobalWildcardEntry {
    var move: BehaviorStateMove
    let resetsContents: Bool
}

nonisolated extension BehaviorGraphInstance {
    /// Runs once an update, from the root graph, before any machine moves.
    func searchGlobalWildcards() {
        guard referenceAncestry.isEmpty else { return }
        let names = waitingEventNames()
        guard !names.isEmpty else { return }
        childGraphs.refreshVariables()
        for name in names where !isEventTaken(name) {
            let routes = globalWildcards().routes(on: name)
            guard !routes.isEmpty else { continue }
            let running = runningGraphs()
            for route in routes where start(route, among: running) {
                noteHandled(name: name)
            }
        }
    }

    /// The events of this pass, and those the referenced graphs raised for theirs.
    private func waitingEventNames() -> [String] {
        eventNames(startingWith: events.active)
    }

    private func eventNames(startingWith own: [BehaviorEvent]) -> [String] {
        var seen: Set<String> = []
        var names = own.compactMap(\.name)
        for graph in runningGraphs().values where graph !== self {
            names += graph.events.pending.compactMap(\.name)
        }
        names.removeAll { !seen.insert($0.lowercased()).inserted }
        return names
    }

    /// The events that wait for the next pass, here and in the running referenced graphs.
    func pendingEventNames() -> [String] {
        eventNames(startingWith: events.pending)
    }

    func globalWildcards() -> BehaviorGlobalWildcardList {
        if let known = machineMemory.globalWildcards {
            return known
        }
        let key = BehaviorGlobalWildcardKey(root: root, followsReferences: references != nil)
        let list = fileCaches?.globalWildcards[key] ?? BehaviorGlobalWildcardWalk.list(from: self)
        machineMemory.globalWildcards = list
        fileCaches?.globalWildcards[key] = list
        return list
    }

    /// This graph under the empty name, and each running referenced graph under its file name.
    /// The game runs one instance of a file for a character.
    private func runningGraphs() -> [String: BehaviorGraphInstance] {
        var running = ["": self]
        var open = [self]
        while let graph = open.popLast() {
            for (name, child) in graph.referencedGraphs.sorted(by: { $0.key < $1.key }) {
                guard let child, child.isActive, running[name] == nil else { continue }
                running[name] = child
                open.append(child)
            }
        }
        return running
    }

    private func graph(
        at path: [String], among running: [String: BehaviorGraphInstance]
    ) -> BehaviorGraphInstance? {
        if let graph = running[path.last.map(ChildGraphs.referenceKey) ?? ""] {
            return graph
        }
        return path.reduce(self as BehaviorGraphInstance?) { holder, name in
            holder?.childGraphs.referencedGraph(named: name)
        }
    }

    /// False when the wildcard's machine is active or its condition fails.
    private func start(
        _ route: BehaviorGlobalWildcardRoute, among running: [String: BehaviorGraphInstance]
    ) -> Bool {
        guard
            let owner = route.steps.last,
            let holder = graph(at: owner.holderPath, among: running),
            !holder.runsMachine(at: owner.machine)
        else { return false }
        if !holder.isActive, route.info.condition != nil {
            childGraphs.pushVariables(into: holder)
        }
        let machines = StateMachines(graph: holder)
        guard machines.isConditionMet(route.info) else { return false }
        let namesNested = route.info.flags & BehaviorTransitionFlag.toNestedStateIsValid != 0
        holder.machineMemory.nextStartStates[owner.machine] = BehaviorNextStartState(
            stateId: owner.stateId, nestedStateId: namesNested ? route.info.toNestedStateId : nil
        )
        for step in route.steps.dropLast().reversed() {
            guard let above = graph(at: step.holderPath, among: running) else { continue }
            guard above.runsMachine(at: step.machine) else {
                above.machineMemory.nextStartStates[step.machine] = .init(stateId: step.stateId)
                continue
            }
            above.machineMemory.wildcardEntries[step.machine, default: []].append(
                BehaviorGlobalWildcardEntry(
                    move: BehaviorStateMove(
                        info: route.info, stateId: step.stateId,
                        effect: machines.effect(for: route.info)
                    ),
                    resetsContents: machines.resetsContents(route.info)
                )
            )
            break
        }
        return true
    }

    private func runsMachine(at target: HKXPointerTarget) -> Bool {
        isActive && machineMemory.machineStates[target]?.isEntered == true
    }
}

nonisolated extension BehaviorGraphInstance.StateMachines {
    /// Whether the transition's effect starts the contents anew when a state is entered again.
    fileprivate func resetsContents(_ info: HKBStateMachineTransitionInfo) -> Bool {
        info.transition
            .flatMap { graph.object(at: $0, as: HKBBlendingTransitionEffect.self) }?
            .selfTransitionMode == HKBBlendingTransitionEffect.resetsOnSelfTransition
    }

    /// Enters the state on a wildcard's path, also when the machine is in it already. No
    /// running blend refuses this.
    func take(
        _ entry: BehaviorGlobalWildcardEntry, in state: inout BehaviorMachineState,
        machine: HKBStateMachine
    ) {
        var move = entry.move
        guard stateInfo(of: machine, id: move.stateId) != nil else { return }
        // The machine's own way to the state is used when its priority is higher.
        let own = candidates(machine: machine, state: state)
            .filter {
                $0.info.toStateId == move.stateId && $0.info.priority > move.info.priority
                    && isOpenToFire($0.info, machine: machine, state: state)
            }
            .max { $0.rank < $1.rank }
        if let own {
            move = .init(info: own.info, stateId: move.stateId, effect: effect(for: own.info))
        }
        if entry.resetsContents, move.stateId == state.currentStateId {
            restartGenerator(ofState: move.stateId, machine: machine)
        }
        start(move, in: &state, machine: machine)
    }
}
