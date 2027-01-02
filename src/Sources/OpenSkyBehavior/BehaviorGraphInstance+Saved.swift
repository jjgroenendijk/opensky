// Reads the state of a graph for a save, and puts it back after a load
// (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

import OpenSkyFormatsAnimation
import OpenSkyGameData

nonisolated extension BehaviorGraphInstance {
    /// What a save keeps of this graph and the graphs it runs; nil while it does not run.
    public var savedState: BehaviorSavedGraph? {
        isActive ? SavedStates(graph: self).read(file: "") : nil
    }

    /// Ends what the graph does and goes on from `saved`. Its next update waits for the clips
    /// that were playing.
    public func restore(_ saved: BehaviorSavedGraph) {
        var clips: [BehaviorClipHold] = []
        SavedStates(graph: self).put(saved, clips: &clips)
        nodeMemory.startClips = BehaviorClipSet(clips)
    }

    struct SavedStates {
        let graph: BehaviorGraphInstance
    }
}

nonisolated extension BehaviorGraphInstance.SavedStates {
    /// The nodes of the file whose state a save keeps.
    private var names: BehaviorNodeNames {
        if let known = graph.fileCaches?.savedNodes {
            return known
        }
        var found: [(target: HKXPointerTarget, name: String)] = []
        var visited: Set<HKXPointerTarget> = []
        var stack = graph.root.map { [$0] } ?? []
        while let target = stack.popLast() {
            guard
                visited.insert(target).inserted, let object = graph.source.object(at: target)
            else { continue }
            if Self.isSaved(object) {
                found.append((target, object.nodeName ?? ""))
            }
            stack += object.references.map(\.target)
        }
        let names = BehaviorNodeNames(found.sorted {
            BehaviorGraphInstance.isOrderedBefore($0.target, $1.target)
        })
        graph.fileCaches?.savedNodes = names
        return names
    }

    private static func isSaved(_ object: any HKBClass) -> Bool {
        object is HKBStateMachine || object is HKBClipGenerator || isModifier(object)
            || object is HKBBehaviorReferenceGenerator
    }

    private static func isModifier(_ object: any HKBClass) -> Bool {
        object is HKBEventDrivenModifier || object is BSLimbIKModifier || object is BSLookAtModifier
    }

    // MARK: - Reading

    func read(file: String) -> BehaviorSavedGraph {
        var saved = BehaviorSavedGraph()
        saved.file = file
        for (target, node) in names.nodes {
            guard
                let state = graph.nodeStates[target], state.isActivated,
                let object = graph.object(at: target) else { continue }
            if object is HKBStateMachine {
                if let machine = graph.machineMemory.machineStates[target], machine.isEntered {
                    saved.machines.append(Self.read(machine, node))
                }
            } else if object is HKBClipGenerator {
                guard state.hasSeeded, !state.playsEmptyClip, !state.isHeldAtStart else { continue }
                saved.clips.append(BehaviorSavedGraph.Clip(
                    node: node, localTime: state.localTime, phase: state.phase,
                    playsBack: state.playsBack, cycleCount: state.cycleCount
                ))
            } else if Self.isModifier(object) {
                let isOn = object is HKBEventDrivenModifier
                    ? state.isModifierRunning : state.flags.first == true
                saved.modifiers.append(BehaviorSavedGraph.Modifier(
                    node: node, isOn: isOn, values: state.weights
                ))
            } else {
                saved.references.append(node)
            }
        }
        saved.variables = variables()
        saved.sequences = (graph.sequenceClock?.elapsed ?? [:]).sorted { $0.key < $1.key }
            .map { BehaviorSavedGraph.Sequence(name: $0.key, seconds: $0.value) }
        saved.children = graph.referencedGraphs.sorted { $0.key < $1.key }
            .compactMap { key, child in
                guard let child, child.isActive else { return nil }
                return Self(graph: child).read(file: key)
            }
        return saved
    }

    /// The graph's variables. One that a graph above also has comes from there.
    private func variables() -> [BehaviorSavedGraph.Variable] {
        let store = graph.variables
        let own = store.names.indices.compactMap { index -> BehaviorSavedGraph.Variable? in
            guard
                let name = store.names[index], store.index(of: name) == index,
                graph.links.parent?.characterValue(of: name) == nil,
                let value = store.value(at: index)
            else { return nil }
            return BehaviorSavedGraph.Variable(name: name, value: value)
        }
        return own + graph.links.undeclared.sorted { $0.key < $1.key }
            .map { BehaviorSavedGraph.Variable(name: $0.key, value: $0.value) }
    }

    private static func read(
        _ machine: BehaviorMachineState, _ node: BehaviorSavedGraph.Node
    ) -> BehaviorSavedGraph.Machine {
        var blends: [BehaviorSavedGraph.Blend] = []
        var next = machine.transition
        while let transition = next {
            blends.append(BehaviorSavedGraph.Blend(transition))
            next = transition.interrupted.first
        }
        return BehaviorSavedGraph.Machine(
            node: node, currentStateId: machine.currentStateId,
            previousStateId: machine.previousStateId, hasSentExit: machine.hasSentExit,
            blends: blends
        )
    }

    // MARK: - Putting back

    func put(_ saved: BehaviorSavedGraph, clips: inout [BehaviorClipHold]) {
        graph.deactivate()
        graph.events.discardAll()
        graph.reachedThisUpdate = []
        graph.activate()
        put(saved.variables)
        for clip in saved.clips {
            put(clip, clips: &clips)
        }
        for modifier in saved.modifiers {
            guard let (target, object) = find(modifier.node), Self.isModifier(object) else {
                continue
            }
            activate(target) { state in
                state.hasSeeded = true
                state.weights = modifier.values
                if object is HKBEventDrivenModifier {
                    state.isModifierRunning = modifier.isOn
                } else if object is BSLookAtModifier {
                    state.flags = [modifier.isOn]
                }
            }
        }
        putChildren(of: saved, clips: &clips)
        // Last, because a blend looks at the nodes below both of its states.
        for machine in saved.machines {
            put(machine)
        }
        graph.sequenceClock?.elapsed = Dictionary(
            saved.sequences.map { ($0.name, $0.seconds) }, uniquingKeysWith: { first, _ in first }
        )
    }

    private func find(
        _ node: BehaviorSavedGraph.Node
    ) -> (target: HKXPointerTarget, object: any HKBClass)? {
        names.target(of: node).flatMap { target in
            graph.object(at: target).map { (target, $0) }
        }
    }

    /// Marks the node as running since the last update, so that one which the graph leaves now
    /// stops as usual.
    private func activate(
        _ target: HKXPointerTarget, _ change: (inout BehaviorNodeState) -> Void = { _ in }
    ) {
        var state = BehaviorNodeState()
        state.isActivated = true
        change(&state)
        graph.nodeStates[target] = state
        graph.reachedThisUpdate.insert(target)
    }

    /// An unknown name is ignored, and a missing one keeps the start value of its file.
    private func put(_ variables: [BehaviorSavedGraph.Variable]) {
        graph.restoreVariables(graph.startVariables)
        for variable in variables where !graph.variables.setValue(
            variable.value, of: variable.name
        ) {
            let name = variable.name.lowercased()
            if graph.links.parent == nil, graph.projectNames().variables.contains(name) {
                graph.links.undeclared[name] = variable.value
            }
        }
    }

    private func put(_ clip: BehaviorSavedGraph.Clip, clips: inout [BehaviorClipHold]) {
        guard
            let (target, object) = find(clip.node), let generator = object as? HKBClipGenerator,
            clip.localTime.isFinite
        else { return }
        activate(target) { state in
            state.hasSeeded = true
            state.localTime = clip.localTime
            state.previousLocalTime = clip.localTime
            state.phase = clip.phase.isFinite ? clip.phase : 0
            state.playsBack = clip.playsBack
            state.cycleCount = clip.cycleCount
        }
        clips.append(graph.clipSource.hold(
            named: generator.animationName, bindingIndex: generator.animationBindingIndex,
            priority: .needed
        ))
    }

    private func putChildren(of saved: BehaviorSavedGraph, clips: inout [BehaviorClipHold]) {
        var left = Dictionary(
            saved.children.map { ($0.file, $0) }, uniquingKeysWith: { first, _ in first }
        )
        for node in saved.references {
            guard
                let (target, object) = find(node),
                let name = (object as? HKBBehaviorReferenceGenerator)?.behaviorName,
                let child = graph.childGraphs.referencedGraph(named: name)
            else { continue }
            activate(target)
            let key = BehaviorGraphInstance.ChildGraphs.referenceKey(name)
            if let state = left.removeValue(forKey: key) {
                Self(graph: child).put(state, clips: &clips)
            }
        }
    }

    /// A machine whose state is gone from the file starts from its start state.
    private func put(_ saved: BehaviorSavedGraph.Machine) {
        let machines = graph.stateMachines
        guard
            let (target, object) = find(saved.node), let machine = object as? HKBStateMachine,
            machines.stateInfo(of: machine, id: saved.currentStateId) != nil
        else { return }
        var state = BehaviorMachineState()
        state.isEntered = true
        state.currentStateId = saved.currentStateId
        state.previousStateId = saved.previousStateId
        state.hasSentExit = saved.hasSentExit
        let isWhole = saved.blends.allSatisfy { blend in
            blend.elapsed.isFinite && blend.duration.isFinite
                && machines.stateInfo(of: machine, id: blend.fromStateId) != nil
                && blend.delayedStateId
                .map { machines.stateInfo(of: machine, id: $0) != nil } != false
        }
        if isWhole {
            state.transition = saved.blends.reversed().reduce(nil) { older, blend in
                BehaviorTransition(blend, interrupted: older)
            }
        }
        if let transition = state.transition {
            // The silent nodes follow from the move that started the blend.
            var before = BehaviorMachineState()
            before.currentStateId = transition.fromStateId
            before.transition = transition.interrupted.first
            machines.silence(
                transition.silentSide, movingTo: transition.delayedStateId ?? state.currentStateId,
                in: &before, machine: machine
            )
            state.silenced = before.silenced
        }
        activate(target)
        graph.machineMemory.machineStates[target] = state
    }
}

nonisolated extension BehaviorSavedGraph.Blend {
    init(_ transition: BehaviorTransition) {
        self.init()
        fromStateId = transition.fromStateId
        elapsed = transition.elapsed
        duration = transition.duration
        blendCurve = transition.blendCurve
        effectFlags = transition.effectFlags
        transitionFlags = transition.transitionFlags
        priority = transition.priority
        delayedStateId = transition.delayedStateId
        silent = switch transition.silentSide {
        case .from: .from
        case .to: .to
        case nil: .none
        }
    }
}

nonisolated extension BehaviorTransition {
    init(_ saved: BehaviorSavedGraph.Blend, interrupted older: BehaviorTransition?) {
        self.init(
            fromStateId: saved.fromStateId, elapsed: saved.elapsed, duration: saved.duration,
            blendCurve: saved.blendCurve, effectFlags: saved.effectFlags,
            transitionFlags: saved.transitionFlags
        )
        priority = saved.priority
        interrupted = older.map { [$0] } ?? []
        delayedStateId = saved.delayedStateId
        silentSide = switch saved.silent {
        case .from: .from
        case .to: .to
        case .none: nil
        }
    }
}
