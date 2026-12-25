// What a save keeps of a running package, and how a loaded actor goes on with it: at the same
// steps, and on a patrol to the same marker
// (docs/skyrim/world/dragon-package-flight.md#the-cruise-start).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated extension PackageTreeRunner {
    /// Nil for a package that ended, and for one with steps that wait behind a finished one.
    func progress(of package: FormID) -> SavedPackageRun? {
        guard
            !isOver, kept.isEmpty, held.isEmpty, unentered.isEmpty,
            goesOn || !running.isEmpty
        else { return nil }
        let steps = runningNodes.compactMap { node in
            running[node].map { step(node, $0.machine) }
        }
        return SavedPackageRun(
            package: package, steps: steps,
            branches: pending.keys.sorted().compactMap { node in
                pending[node].map { SavedPackageBranch(node: node, child: $0) }
            },
            retries: retries.sorted(),
            finds: SavedPackageFinds(
                lists: objectLists.mapValues { $0.map(SavedPackageFind.init) },
                targets: runningNodes.compactMap { node in
                    running[node].flatMap { Self.target(node, $0.machine) }
                }
            )
        )
    }

    /// Nil for a step at its first target that has taken nothing.
    private static func target(
        _ node: Int, _ machine: PackageProcedureMachine
    ) -> SavedPackageTarget? {
        guard machine.targetIndex > 0 || machine.activations > 0 else { return nil }
        return SavedPackageTarget(
            node: node, index: machine.targetIndex, taken: machine.activations
        )
    }

    private func step(_ node: Int, _ machine: PackageProcedureMachine) -> SavedPackageStep {
        SavedPackageStep(
            node: node, stop: machine.pathIndex, walksBack: machine.walksBack,
            isWaiting: machine.state == .waiting, seconds: machine.timer
        )
    }

    /// Puts the steps of a save back, for `changeLevel` to start. False when the tree has no
    /// such steps, as after a change of the plugin.
    @MainActor
    mutating func resume(_ saved: SavedPackageRun, host: inout some PackageTreeHost) -> Bool {
        let active = saved.steps.map(\.node) + saved.branches.map(\.node) + saved.retries
        let leaves = saved.steps.compactMap { step in
            leaf(at: step.node).map { (step, $0) }
        }
        guard
            !active.isEmpty, active.allSatisfy(tree.nodes.indices.contains),
            leaves.count == saved.steps.count,
            saved.branches.allSatisfy({
                tree.nodes[$0.node].children.indices.contains($0.child)
            })
        else { return false }
        // The setup of a step reads the list that an earlier Find filled.
        objectLists = saved.finds.lists.mapValues { $0.compactMap(PackageFind.init) }
        for node in active {
            markPath(to: node)
        }
        for branch in saved.branches {
            pending[branch.node] = branch.child
        }
        retries = Set(saved.retries)
        for (step, leaf) in leaves {
            let setup = host.setup(for: leaf, objectLists: objectLists)
            var machine = PackageProcedureMachine(setup: setup.setup)
            machine.resume(step)
            if let target = saved.finds.targets.first(where: { $0.node == step.node }) {
                machine.targetIndex = target.index
                machine.activations = target.taken
            }
            allowsConversation = allowsConversation
                || setup.setup.sandbox?.allowsConversation == true
            running[leaf.node] = PackageRunningLeaf(leaf: leaf, machine: machine, setup: setup)
        }
        return true
    }

    private func leaf(at node: Int) -> PackageProcedureLeaf? {
        guard
            tree.nodes.indices.contains(node),
            case let .procedure(leaf) = tree.nodes[node].content
        else { return nil }
        return leaf
    }

    /// Each branch above `node` runs the child on the way to it.
    private mutating func markPath(to node: Int) {
        var child = node
        while let parent = tree.nodes[child].parent {
            switch tree.nodes[parent].content {
            case .branch(.sequence):
                cursors[parent] = tree.nodes[parent].children.firstIndex(of: child)
            case .branch(.simultaneous):
                live[parent, default: []].insert(child)
            default:
                break
            }
            child = parent
        }
    }
}

nonisolated extension SavedPackageFind {
    fileprivate init(_ find: PackageFind) {
        self.init(
            reference: find.reference, item: find.item, count: find.count,
            place: find.place.rawValue
        )
    }
}

nonisolated extension PackageFind {
    /// Nil for a place this build does not know.
    fileprivate init?(_ saved: SavedPackageFind) {
        guard let place = Place(rawValue: saved.place) else { return nil }
        self.init(
            reference: saved.reference, item: saved.item, count: saved.count, place: place
        )
    }
}

nonisolated extension PackageProcedureMachine {
    fileprivate mutating func resume(_ step: SavedPackageStep) {
        // A plugin change can shorten the patrol, which then starts as a new one does.
        if step.stop <= path.count {
            pathIndex = step.stop
            walksBack = step.walksBack
        }
        timer = step.seconds
        if kind == .wait, step.isWaiting {
            state = .waiting
        }
    }
}
