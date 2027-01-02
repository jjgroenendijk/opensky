// Which half of a synchronized clip a running graph would start on an event. The test for room
// needs the clip's start before any actor gets its event
// (docs/skyrim/animation/paired-animations.md#the-test-for-room).

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// Nil when the graph takes the event to no synchronized clip, or the clip is missing. An
    /// active node takes the event first, else a global wildcard does.
    public func pairedHalf(onEvent name: String) -> BehaviorSynchronizedMark? {
        let active = openTransition(on: name)
        guard let info = active?.info else {
            guard active == nil else { return nil }
            return globalWildcards().routes(on: name).lazy
                .compactMap { self.pairedHalf(of: $0) }.first
        }
        return active.flatMap { $0.graph.pairedHalf(of: info, in: $0.machine) }
    }

    private func pairedHalf(of route: BehaviorGlobalWildcardRoute) -> BehaviorSynchronizedMark? {
        guard let owner = route.steps.last else { return nil }
        let holder = owner.holderPath.reduce(self as BehaviorGraphInstance?) { above, name in
            above?.childGraphs.referencedGraph(named: name)
        }
        guard
            let holder,
            let machine = holder.object(at: owner.machine, as: HKBStateMachine.self)
        else { return nil }
        if !holder.isActive {
            childGraphs.pushVariables(into: holder)
        }
        guard StateMachines(graph: holder).isConditionMet(route.info) else { return nil }
        return holder.pairedHalf(of: route.info, in: machine)
    }

    private func pairedHalf(
        of info: HKBStateMachineTransitionInfo, in machine: HKBStateMachine
    ) -> BehaviorSynchronizedMark? {
        let nested = info.flags & BehaviorTransitionFlag.toNestedStateIsValid != 0
            ? info.toNestedStateId : nil
        var descent = PairedHalfDescent(nestedStateId: nested)
        let state = StateMachines(graph: self).stateInfo(of: machine, id: info.toStateId)?.info
        return descent.half(below: state?.generator, in: self, depth: 0)
    }
}

/// The way down from the state an event enters to its synchronized clip.
nonisolated private struct PairedHalfDescent {
    /// The state the transition names for the next machine on the way.
    var nestedStateId: Int?

    mutating func half(
        below target: HKXPointerTarget?, in graph: BehaviorGraphInstance, depth: Int
    ) -> BehaviorSynchronizedMark? {
        guard
            let target, depth < BehaviorGraphInstance.maximumDepth,
            let node = graph.compiledNode(at: target)
        else { return nil }
        switch node.object {
        case let generator as BSSynchronizedClipGenerator:
            return Self.mark(of: generator, in: graph)
        case let machine as HKBStateMachine:
            let id = nestedStateId ?? machine.startStateId
            nestedStateId = nil
            let state = BehaviorGraphInstance.StateMachines(graph: graph)
                .stateInfo(of: machine, id: id)?.info
            return half(below: state?.generator, in: graph, depth: depth + 1)
        case let selector as HKBManualSelectorGenerator:
            let index = graph.boundValues(of: node)
                .int("m_selectedGeneratorIndex", or: selector.selectedGeneratorIndex)
            guard selector.generators.indices.contains(index) else { return nil }
            return half(below: selector.generators[index], in: graph, depth: depth + 1)
        case let reference as HKBBehaviorReferenceGenerator:
            guard
                let name = reference.behaviorName,
                let child = graph.childGraphs.referencedGraph(named: name)
            else { return nil }
            return half(below: child.root, in: child, depth: depth + 1)
        default:
            for child in node.children {
                if let found = half(below: child, in: graph, depth: depth + 1) {
                    return found
                }
            }
            return nil
        }
    }

    private static func mark(
        of generator: BSSynchronizedClipGenerator, in graph: BehaviorGraphInstance
    ) -> BehaviorSynchronizedMark? {
        guard
            let played = generator.clipGenerator
                .flatMap({ graph.object(at: $0, as: HKBClipGenerator.self) }),
            let clip = graph.clipSource.clipNow(
                named: played.animationName, bindingIndex: played.animationBindingIndex
            )
        else { return nil }
        var mark = BehaviorSynchronizedMark(generator, clipProgress: 0)
        mark.start = PairedBehaviorClip.start(in: clip, prefix: generator.syncAnimPrefix ?? "")
        return mark
    }
}
