// Entering a state starts its generator from the beginning. A state that is still
// blending out, or that the last update reached, keeps its node state otherwise, so a
// clip that already played to its end would stay there.

import Foundation
import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance.StateMachines {
    /// Deactivates the incoming state's nodes, except those the outgoing state shares.
    /// The swinging blade trap needs this: its script raises `Single` again in the
    /// update after `Reset`, while the finished swing is still blending out.
    func restartGenerator(ofState stateId: Int, leaving currentId: Int, machine: HKBStateMachine) {
        guard
            stateId != currentId,
            let incoming = stateInfo(of: machine, id: stateId) else { return }
        let stale = subtree(at: incoming.info.generator)
            .subtracting(subtree(ofState: currentId, machine: machine))
            .filter { graph.nodeStates[$0] != nil }
        guard !stale.isEmpty else { return }
        graph.deactivateNodes(stale)
    }

    /// Deactivates every running node of a state that is entered again.
    func restartGenerator(ofState stateId: Int, machine: HKBStateMachine) {
        graph.deactivateNodes(
            subtree(ofState: stateId, machine: machine).filter { graph.nodeStates[$0] != nil }
        )
    }

    /// The nodes of a state: its generator and all below it, in this file.
    func subtree(ofState stateId: Int, machine: HKBStateMachine) -> Set<HKXPointerTarget> {
        subtree(at: stateInfo(of: machine, id: stateId)?.info.generator)
    }

    private func subtree(at root: HKXPointerTarget?) -> Set<HKXPointerTarget> {
        guard let root else { return [] }
        if let known = graph.fileCaches?.subtrees[root] {
            return known
        }
        var nodes: Set<HKXPointerTarget> = []
        collectSubtree(at: root, depth: 0, into: &nodes)
        graph.fileCaches?.subtrees[root] = nodes
        return nodes
    }

    private func collectSubtree(
        at target: HKXPointerTarget, depth: Int, into targets: inout Set<HKXPointerTarget>
    ) {
        guard
            depth < BehaviorGraphInstance.maximumDepth, targets.insert(target).inserted,
            let node = graph.compiledNode(at: target) else { return }
        for child in node.children {
            collectSubtree(at: child, depth: depth + 1, into: &targets)
        }
    }
}
