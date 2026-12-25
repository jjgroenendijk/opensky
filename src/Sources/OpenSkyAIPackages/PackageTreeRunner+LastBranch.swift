// A Simultaneous branch with nothing after it runs again as a whole: a finished child stays
// and is tested again, the children before it go on, and those after it wait
// (docs/skyrim/ai/package-steps.md#a-last-branch-that-is-simultaneous).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

nonisolated extension PackageTreeRunner {
    /// A step that succeeded stays when nothing follows it.
    @MainActor
    mutating func keepLast(_ node: Int, host: inout some PackageTreeHost) {
        guard
            let lastStep, lastStep.leaf.node == node,
            !isFollowed(node, countsLive: false, host: &host)
        else { return }
        running[node] = lastStep
        kept.insert(node)
    }

    /// Lets the children of each last Simultaneous branch run up to the first finished one.
    /// `releases` is false while a finished child may still finish again in this update.
    @MainActor
    mutating func balance(releases: Bool = true, host: inout some PackageTreeHost) {
        guard needsBalance else { return }
        for (branch, node) in tree.nodes.enumerated()
            where node.content == .branch(.simultaneous) && !node.waitsForAll && !isHeld(branch)
        {
            var isBlocked = false
            for child in node.children {
                if isBlocked {
                    hold(child)
                } else if releases {
                    release(child, host: &host)
                }
                isBlocked = isBlocked || isFinished(child)
            }
        }
    }

    var needsBalance: Bool {
        !kept.isEmpty || !retries.isEmpty || !held.isEmpty || !unentered.isEmpty
    }

    /// Whether `node` waits behind a finished child of a last Simultaneous branch.
    func isHeld(_ node: Int) -> Bool {
        var child = node
        while let parent = tree.nodes[child].parent {
            let branch = tree.nodes[parent]
            if
                branch.content == .branch(.simultaneous), !branch.waitsForAll,
                branch.children.prefix(while: { $0 != child }).contains(where: isFinished)
            {
                return true
            }
            child = parent
        }
        return false
    }

    /// Whether a child that nothing follows is finished in this update.
    private func isFinished(_ node: Int) -> Bool {
        let entry = tree.nodes[node]
        return switch entry.content {
        case .procedure:
            retries.contains(node) || kept.contains(node) && finished(node) == true
        case .branch(.simultaneous) where entry.waitsForAll:
            retries.contains(node) || live[node] != nil
                && entry.children.allSatisfy { !runs($0) || isFinished($0) }
        case .branch:
            retries.contains(node) || entry.children.contains(where: isFinished)
        }
    }

    /// Whether a step of `node` runs or waits for the next update.
    private func runs(_ node: Int) -> Bool {
        running.keys.contains { isWithin($0, node) } || pending.keys.contains { isWithin($0, node) }
            || retries.contains { isWithin($0, node) }
    }

    private func isWithin(_ node: Int, _ ancestor: Int) -> Bool {
        node == ancestor || isDescendant(node, of: ancestor)
    }

    private mutating func hold(_ child: Int) {
        for leaf in runningNodes where isWithin(leaf, child) {
            held[leaf] = running.removeValue(forKey: leaf)
            commands.removeAll { $0.leaf == leaf }
            if mover == leaf {
                mover = nil
            }
        }
    }

    /// The steps go on with the state they had. A walk is asked for again.
    @MainActor
    private mutating func release(_ child: Int, host: inout some PackageTreeHost) {
        for leaf in held.keys.sorted() where isWithin(leaf, child) {
            running[leaf] = held.removeValue(forKey: leaf)
            if
                host.startsProcedures, let machine = running[leaf]?.machine,
                machine.state == .moving
            {
                collect(machine.lastGoal.map { [.move(to: $0)] } ?? [], from: leaf)
            }
        }
        if unentered.remove(child) != nil {
            _ = enter(child, host: &host)
        }
    }
}
