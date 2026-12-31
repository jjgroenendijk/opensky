// Finds the clips a graph plays from its start states, so they load before its first
// update, which waits for them. A state machine is followed into its
// start state only; every other node into all of its children.

import Foundation
import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance.ChildGraphs {
    /// Every clip the start states reach, each name once.
    func startClipNames() -> [String] {
        var names: [String] = []
        var visited: Set<HKXPointerTarget> = []
        collectClipNames(at: graph.root, depth: 0, visited: &visited, into: &names)
        var seen: Set<String> = []
        return names.filter { seen.insert($0.lowercased()).inserted }
    }

    private func collectClipNames(
        at target: HKXPointerTarget?,
        depth: Int,
        visited: inout Set<HKXPointerTarget>,
        into names: inout [String]
    ) {
        guard
            let target, depth < BehaviorGraphInstance.maximumDepth, visited.insert(target).inserted,
            let node = graph.compiledNode(at: target)
        else { return }
        switch node.object {
        case let clip as HKBClipGenerator:
            if let name = clip.animationName {
                names.append(name)
            }
        case let machine as HKBStateMachine:
            let start = graph.stateMachines.stateInfo(of: machine, id: machine.startStateId)?.info
                .generator
            collectClipNames(at: start, depth: depth + 1, visited: &visited, into: &names)
        case let reference as HKBBehaviorReferenceGenerator:
            guard
                let name = reference.behaviorName,
                let child = graph.childGraphs.referencedGraph(named: name)
            else { return }
            // Pointer targets are per file, so the child starts its own visited set.
            var childVisited: Set<HKXPointerTarget> = []
            child.childGraphs.collectClipNames(
                at: child.root, depth: depth + 1, visited: &childVisited, into: &names
            )
        default:
            for child in node.children {
                collectClipNames(at: child, depth: depth + 1, visited: &visited, into: &names)
            }
        }
    }
}
