// What the tree does after a procedure ends: the next child of a sequence, the end
// of a simultaneous branch, and the end or restart of the whole tree.

import OpenSkyFormatsESM
import OpenSkyWorldInterface

nonisolated extension PackageTreeRunner {
    /// True when the procedure succeeded, false when it failed, nil while it runs. A
    /// seated sit counts as success when it completes the package (`FNAM`) or a later
    /// sequence step waits on it, as the dragon perch-then-shout template needs.
    func finished(_ node: Int) -> Bool? {
        guard let leaf = running[node] else { return nil }
        switch leaf.machine.state {
        case .complete: return true
        case .failed: return false
        case .seated where leaf.leaf.completesPackage || hasLaterSequenceStep(node): return true
        // An Activate is done once the actor sits in its furniture target.
        case .seated where leaf.machine.kind == .activate: return true
        default: return nil
        }
    }

    private func hasLaterSequenceStep(_ node: Int) -> Bool {
        guard
            let parent = tree.nodes[node].parent,
            case .branch(.sequence) = tree.nodes[parent].content
        else { return false }
        return tree.nodes[parent].children.last != node
    }

    @MainActor
    mutating func settle(_ node: Int, host: inout some PackageTreeHost) {
        guard let leaf = running[node] else { return }
        lapped = lapped || (leaf.leaf.completesPackage && leaf.machine.laps > 0)
        guard let success = finished(node) else { return }
        retire(node)
        completed = completed || (success && leaf.leaf.completesPackage)
        propagate(from: node, success: success, host: &host)
    }

    /// Drops a finished procedure. A find hands what it found to its object list.
    mutating func retire(_ node: Int) {
        guard let leaf = running.removeValue(forKey: node) else { return }
        lastFinished = leaf.machine
        if leaf.machine.kind == .travel, leaf.machine.state == .complete {
            travelsEnded += 1
        }
        lacksPlace = lacksPlace || leaf.machine.place.isLost
        finishedSeats[node] = leaf.machine.sandbox.seat ?? leaf.setup.seat
        if mover == node {
            mover = nil
        }
        let output = PackageProcedureParameters.findOutput
        if
            leaf.leaf.kind == .find, leaf.machine.state == .complete,
            leaf.leaf.inputIndexes.indices.contains(output),
            let list = leaf.leaf.inputIndexes[output]
        {
            objectLists[list] = leaf.machine.found
        }
    }

    /// Starts the steps and repeats that waited for this update.
    @MainActor
    mutating func goOn(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        for node in pending.keys.sorted() {
            guard let first = pending.removeValue(forKey: node) else { continue }
            let entry = run(node, from: first, host: &host)
            if entry == .succeeded, restarts(node) {
                continue
            }
            if entry != .running {
                propagate(from: node, success: entry == .succeeded, host: &host)
            }
        }
        return drain()
    }

    /// True for a branch with the repeat flag, which then goes on in the next update. A
    /// simultaneous branch has no repeat.
    mutating func restarts(_ node: Int) -> Bool {
        guard
            tree.nodes[node].repeats, tree.nodes[node].content != .branch(.simultaneous)
        else { return false }
        pending[node] = 0
        return true
    }

    /// True when the sequence `node` runs what follows `child` in the next update. Only a
    /// Find goes on at once (docs/skyrim/ai/package-schedules.md#procedure-tree).
    mutating func waitsAfter(_ child: Int, in node: Int) -> Bool {
        let next = (cursors[node] ?? 0) + 1
        guard next < tree.nodes[node].children.count, !isFind(child) else { return false }
        pending[node] = next
        return true
    }

    private func isFind(_ node: Int) -> Bool {
        guard case let .procedure(leaf) = tree.nodes[node].content else { return false }
        return leaf.kind == .find
    }

    @MainActor
    private mutating func propagate(
        from node: Int, success: Bool, host: inout some PackageTreeHost
    ) {
        var child = node
        var succeeded = success
        while let parent = tree.nodes[child].parent {
            switch tree.nodes[parent].content {
            case .branch(.sequence) where succeeded:
                guard !waitsAfter(child, in: parent) else { return }
                let next = advanceSequence(
                    parent, from: (cursors[parent] ?? 0) + 1, host: &host
                )
                guard next != .running else { return }
                succeeded = next == .succeeded
            case .branch(.simultaneous):
                if succeeded {
                    stopSubtree(of: parent)
                } else {
                    live[parent]?.remove(child)
                    guard live[parent]?.isEmpty != false else { return }
                }
            default:
                break
            }
            if succeeded, restarts(parent) {
                return
            }
            child = parent
        }
        outcome = succeeded ? .succeeded : .failed
    }

    /// Stops every procedure below `node`, as a simultaneous branch does when one child ends.
    mutating func stopSubtree(of node: Int) {
        for leaf in runningNodes where isDescendant(leaf, of: node) {
            if let stopped = running.removeValue(forKey: leaf) {
                finishedSeats[leaf] = stopped.machine.sandbox.seat ?? stopped.setup.seat
            }
            if mover == leaf {
                mover = nil
            }
        }
        for branch in pending.keys where isDescendant(branch, of: node) {
            pending[branch] = nil
        }
    }

    private func isDescendant(_ node: Int, of ancestor: Int) -> Bool {
        var current = tree.nodes[node].parent
        while let parent = current {
            if parent == ancestor {
                return true
            }
            current = tree.nodes[parent].parent
        }
        return false
    }
}
