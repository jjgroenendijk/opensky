// How long a clip that an event would start takes to reach one of its marks, without playing
// it. See docs/skyrim/combat/npc-aim.md#the-time-until-the-shot-leaves.

import Foundation
import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// Seconds from `event` to `mark` in the clip the graph would start now. The smallest when
    /// several clips fit, and nil when none has the mark or the clip still loads.
    public func seconds(until mark: String, after event: String) -> Float? {
        MarkTiming(graph: self, mark: mark).seconds(after: event)
    }
}

nonisolated private struct MarkTiming {
    let graph: BehaviorGraphInstance
    let mark: String

    func seconds(after event: String) -> Float? {
        var times: [Float] = []
        if let id = graph.events.index(of: event) {
            for (target, state) in graph.machineMemory.machineStates where state.isEntered {
                guard
                    let machine = graph.object(at: target, as: HKBStateMachine.self),
                    let info = transition(on: id, of: machine, in: state),
                    let next = graph.stateMachines.stateInfo(of: machine, id: info.toStateId)
                else { continue }
                let nested = info.flags & BehaviorTransitionFlag.toNestedStateIsValid != 0
                times += marks(
                    under: next.info.generator, nested: nested ? info.toNestedStateId : nil,
                    depth: 0
                )
            }
        }
        for case let child? in graph.referencedGraphs.values {
            if let time = MarkTiming(graph: child, mark: mark).seconds(after: event) {
                times.append(time)
            }
        }
        return times.min()
    }

    private func transition(
        on id: Int, of machine: HKBStateMachine, in state: BehaviorMachineState
    ) -> HKBStateMachineTransitionInfo? {
        graph.stateMachines.candidates(machine: machine, state: state)
            .filter {
                $0.info.eventId == id
                    && graph.stateMachines.isOpenToFire($0.info, machine: machine, state: state)
            }
            .max { $0.rank < $1.rank }?.info
    }

    /// The times of the mark in every clip that starts when `target` does.
    private func marks(under target: HKXPointerTarget?, nested: Int?, depth: Int) -> [Float] {
        guard
            depth < BehaviorGraphInstance.maximumDepth, let target,
            let node = graph.compiledNode(at: target)
        else { return [] }
        let bound = graph.boundValues(of: node)
        switch node.object {
        case let clip as HKBClipGenerator:
            return time(in: clip, bound: bound).map { [$0] } ?? []
        case let machine as HKBStateMachine:
            let start = nested ?? bound.int("startStateId", or: machine.startStateId)
            let state = graph.stateMachines.stateInfo(of: machine, id: start)?.info
            return marks(under: state?.generator, nested: nil, depth: depth + 1)
        case let selector as HKBManualSelectorGenerator:
            let index = bound.int(
                "m_selectedGeneratorIndex", or: selector.selectedGeneratorIndex
            )
            guard selector.generators.indices.contains(index) else { return [] }
            return marks(under: selector.generators[index], nested: nested, depth: depth + 1)
        case let reference as HKBBehaviorReferenceGenerator:
            guard
                let name = reference.behaviorName,
                let child = graph.childGraphs.referencedGraph(named: name, talliesMiss: false)
            else { return [] }
            return MarkTiming(graph: child, mark: mark)
                .marks(under: child.root, nested: nil, depth: depth + 1)
        default:
            return node.children.flatMap { marks(under: $0, nested: nested, depth: depth + 1) }
        }
    }

    private func time(
        in generator: HKBClipGenerator, bound: [String: BehaviorVariableValue]
    ) -> Float? {
        guard
            let clip = graph.clipSource.clip(
                named: generator.animationName, bindingIndex: generator.animationBindingIndex
            )
        else { return nil }
        let window = BehaviorClipWindow(clip, generator: generator)
        let speed = BehaviorGraphInstance.Clips.playbackSpeed(
            bound.float("m_playbackSpeed", or: generator.playbackSpeed)
        )
        guard speed > 0 else { return nil }
        let authored = generator.triggers
            .flatMap { graph.object(at: $0, as: HKBClipTriggerArray.self) }?.triggers
            .filter { graph.events.name(at: $0.event.id).map(isMark) == true }
            .map { $0.time(in: window) } ?? []
        let annotated = generator.skipsAnnotations ? [] : clip.annotations
            .filter { isMark($0.text) }.map { $0.time - window.start }
        return (authored + annotated).filter { $0 >= 0 }.min().map { $0 / speed }
    }

    /// An annotation may carry a payload after a dot.
    private func isMark(_ text: String) -> Bool {
        text.prefix { $0 != "." }.caseInsensitiveCompare(mark) == .orderedSame
    }
}
