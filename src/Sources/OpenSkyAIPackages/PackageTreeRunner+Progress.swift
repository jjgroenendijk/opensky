// What the tree does after a procedure ends: the next child of a sequence, the end
// of a simultaneous branch, and the end or restart of the whole tree
// (docs/skyrim/ai/package-steps.md#a-step-that-fails).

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
        case .seated where leaf.leaf.completesPackage || hasLaterSequenceStep(node)
            || isAwaitedWithOthers(node): return true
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

    /// Its simultaneous branch ends only once this step is finished too, as in the Eat template.
    private func isAwaitedWithOthers(_ node: Int) -> Bool {
        tree.nodes[node].parent.map { tree.nodes[$0].waitsForAll } ?? false
    }

    @MainActor
    mutating func settle(_ node: Int, host: inout some PackageTreeHost) {
        guard let leaf = running[node] else { return }
        guard !kept.contains(node) else { return settleRepeat(of: leaf) }
        guard let success = finished(node) else { return }
        retire(node)
        completed = completed || (success && leaf.leaf.completesPackage)
        if success {
            keepLast(node, host: &host)
        }
        propagate(from: node, success ? .succeeded : fail(node, host: &host), host: &host)
    }

    /// A failed step with something after it is passed. Any other runs again in the next
    /// update, and the steps beside it go on.
    @MainActor
    mutating func fail(_ node: Int, host: inout some PackageTreeHost) -> Entry {
        guard !isFollowed(node, host: &host) else { return .failed }
        retries.insert(node)
        return .running
    }

    /// Whether the tree goes on after `node`: with a later step, or with a repeat. With
    /// `countsLive` a branch that waits for all its children stops the search while others run.
    @MainActor
    func isFollowed(
        _ node: Int, countsLive: Bool = true, host: inout some PackageTreeHost
    ) -> Bool {
        var child = node
        while let parent = tree.nodes[child].parent {
            let branch = tree.nodes[parent]
            switch branch.content {
            case .branch(.sequence):
                let later = branch.children.drop { $0 != child }.dropFirst()
                if later.contains(where: { isValid($0, host: &host) }) {
                    return true
                }
            case .branch(.simultaneous) where branch.waitsForAll && countsLive:
                guard live[parent]?.subtracting([child]).isEmpty != false else { return false }
            default:
                break
            }
            if branch.repeats, branch.content != .branch(.simultaneous) {
                return true
            }
            child = parent
        }
        return false
    }

    @MainActor
    private func isValid(_ node: Int, host: inout some PackageTreeHost) -> Bool {
        let conditions = tree.nodes[node].conditions
        return conditions.isEmpty || host.passes(conditions)
    }

    /// Drops a finished procedure. A find hands what it found to its object list.
    mutating func retire(_ node: Int) {
        guard let leaf = running.removeValue(forKey: node) else { return }
        lastStep = leaf
        if leaf.machine.kind == .travel, leaf.machine.state == .complete {
            travelsEnded += 1
        }
        finishedSeats[node] = leaf.machine.sandbox.seat ?? leaf.setup.seat
        if mover == node {
            mover = nil
        }
        if leaf.machine.state == .complete {
            fillList(from: leaf)
        }
    }

    private mutating func fillList(from leaf: PackageRunningLeaf) {
        let output = PackageProcedureParameters.findOutput
        if
            leaf.leaf.kind == .find, leaf.leaf.inputIndexes.indices.contains(output),
            let list = leaf.leaf.inputIndexes[output]
        {
            objectLists[list] = leaf.machine.found
        }
    }

    /// The tree is over. Its last step stays, also when the steps after it became invalid.
    mutating func end() {
        hasEnded = true
        guard kept.isEmpty, let lastStep, lastStep.machine.state != .failed else { return }
        running[lastStep.leaf.node] = lastStep
        kept.insert(lastStep.leaf.node)
    }

    /// A repeat of the last step moves nothing on. One that failed starts anew in the next
    /// update.
    private mutating func settleRepeat(of leaf: PackageRunningLeaf) {
        let node = leaf.leaf.node
        fillList(from: leaf)
        guard let success = finished(node) else { return }
        if mover == node {
            mover = nil
        }
        if !success {
            running[node] = nil
            kept.remove(node)
            retries.insert(node)
        }
    }

    /// The finished walks of the steps no longer count.
    mutating func forgetWalks() {
        for node in Array(running.keys) {
            running[node]?.machine.place.walkIsDone = false
        }
    }

    /// Starts the steps and repeats that waited for this update, and the failed steps again.
    @MainActor
    mutating func goOn(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        let failed = retries.sorted().filter { !isHeld($0) }
        for node in pending.keys.sorted() where !isHeld(node) {
            guard let first = pending.removeValue(forKey: node) else { continue }
            let entry = finish(node, run(node, from: first, host: &host), host: &host)
            propagate(from: node, entry, host: &host)
        }
        for node in failed {
            guard retries.remove(node) != nil else { continue }
            let entry = enter(node, host: &host)
            if entry == .skipped {
                retries.insert(node)
            }
            propagate(from: node, entry, host: &host)
        }
        // A failed step may fail again in this update, so what waits behind it waits on.
        balance(releases: false, host: &host)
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
    /// Find that succeeds goes on at once (docs/skyrim/ai/package-steps.md#procedure-tree).
    mutating func waitsAfter(_ child: Int, in node: Int, failed: Bool) -> Bool {
        let next = (cursors[node] ?? 0) + 1
        guard next < tree.nodes[node].children.count, failed || !isFind(child)
        else { return false }
        pending[node] = next
        return true
    }

    private func isFind(_ node: Int) -> Bool {
        guard case let .procedure(leaf) = tree.nodes[node].content else { return false }
        return leaf.kind == .find
    }

    /// Moves the tree on from a finished node.
    @MainActor
    private mutating func propagate(
        from node: Int, _ result: Entry, host: inout some PackageTreeHost
    ) {
        guard result == .succeeded || result == .failed else { return }
        var child = node
        while let parent = tree.nodes[child].parent {
            switch tree.nodes[parent].content {
            case .branch(.sequence):
                let failed = child == node && result == .failed
                guard !waitsAfter(child, in: parent, failed: failed) else { return }
                let next = advanceSequence(
                    parent, from: (cursors[parent] ?? 0) + 1, host: &host
                )
                guard next != .running else { return }
            case .branch(.simultaneous):
                live[parent]?.remove(child)
                if tree.nodes[parent].waitsForAll, live[parent]?.isEmpty == false {
                    return
                }
                if isFollowed(parent, countsLive: false, host: &host) {
                    stopSubtree(of: parent)
                }
            default:
                break
            }
            guard !restarts(parent) else { return }
            child = parent
        }
        end()
    }

    /// Stops every procedure below `node`, as a simultaneous branch does when one child ends.
    mutating func stopSubtree(of node: Int) {
        for leaf in runningNodes where isDescendant(leaf, of: node) {
            if let stopped = running.removeValue(forKey: leaf) {
                finishedSeats[leaf] = stopped.machine.sandbox.seat ?? stopped.setup.seat
            }
            kept.remove(leaf)
            if mover == leaf {
                mover = nil
            }
        }
        held = held.filter { !isDescendant($0.key, of: node) }
        for branch in pending.keys where isDescendant(branch, of: node) {
            pending[branch] = nil
        }
        retries = retries.filter { !isDescendant($0, of: node) }
    }

    func isDescendant(_ node: Int, of ancestor: Int) -> Bool {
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
