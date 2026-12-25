// What a save keeps of a running package, and how a loaded actor goes on with it: at the same
// steps, and on a patrol to the same marker
// (docs/skyrim/world/dragon-package-flight.md#the-cruise-start).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated extension PackageTreeRunner {
    /// Nil for a package that has not started.
    func progress(of package: FormID) -> SavedPackageRun? {
        guard
            goesOn || hasEnded || !running.isEmpty || !held.isEmpty
        else { return nil }
        let steps = runningNodes.compactMap { node in
            running[node].map { step(node, $0.machine) }
        }
        var saved = SavedPackageRun(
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
        saved.tree = savedTree()
        return saved
    }

    private func savedTree() -> SavedPackageTree {
        var saved = SavedPackageTree(nodeCount: tree.nodes.count)
        saved.isCompleted = completed
        saved.hasEnded = hasEnded
        saved.cursors = cursors
        saved.live = live.mapValues { $0.sorted() }
        saved.drawn = drawn.mapValues { $0.sorted() }
        saved.kept = kept.sorted()
        saved.done = runningNodes.filter { running[$0]?.machine.state == .complete }
        saved.held = held.keys.sorted().compactMap { node in
            held[node].map { step(node, $0.machine) }
        }
        saved.unentered = unentered.sorted()
        for node in runningNodes {
            guard let machine = running[node]?.machine else { continue }
            if machine.barrage != WeaponBarrageProgress() {
                saved.barrages.append(SavedPackageBarrage(
                    node: node, done: machine.barrage.done,
                    attacksLeft: machine.barrage.attacksLeft
                ))
            }
            if machine.kind == .sandbox {
                saved.sandboxes.append(machine.savedSandbox(node: node))
            }
        }
        return saved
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
        guard fits(saved) else { return false }
        // The setup of a step reads the list that an earlier Find filled.
        objectLists = saved.finds.lists.mapValues { $0.compactMap(PackageFind.init) }
        for node in saved.steps.map(\.node) + saved.branches.map(\.node) + saved.retries {
            markPath(to: node)
        }
        for branch in saved.branches {
            pending[branch.node] = branch.child
        }
        retries = Set(saved.retries)
        for step in saved.steps {
            running[step.node] = resumed(step, of: saved, host: &host)
        }
        guard let rest = saved.tree else { return true }
        completed = rest.isCompleted
        hasEnded = rest.hasEnded
        cursors = rest.cursors
        live = rest.live.mapValues(Set.init)
        drawn = rest.drawn.mapValues(Set.init)
        kept = Set(rest.kept)
        for step in rest.held {
            held[step.node] = resumed(step, of: saved, host: &host)
        }
        unentered = Set(rest.unentered)
        return true
    }

    /// Whether this tree has every step and branch of the save.
    private func fits(_ saved: SavedPackageRun) -> Bool {
        let steps = saved.steps + (saved.tree?.held ?? [])
        let nodes = saved.branches.map(\.node) + saved.retries + (saved.tree?.unentered ?? [])
        return !(steps.isEmpty && nodes.isEmpty && saved.tree?.hasEnded != true)
            && saved.tree.map { $0.nodeCount == tree.nodes.count } != false
            && steps.allSatisfy { leaf(at: $0.node) != nil }
            && nodes.allSatisfy(tree.nodes.indices.contains)
            && saved.branches.allSatisfy {
                tree.nodes[$0.node].children.indices.contains($0.child)
            }
    }

    @MainActor
    private mutating func resumed(
        _ step: SavedPackageStep, of saved: SavedPackageRun, host: inout some PackageTreeHost
    ) -> PackageRunningLeaf? {
        guard let leaf = leaf(at: step.node) else { return nil }
        let setup = host.setup(for: leaf, objectLists: objectLists)
        var machine = PackageProcedureMachine(setup: setup.setup)
        machine.resume(step)
        if let target = saved.finds.targets.first(where: { $0.node == step.node }) {
            machine.targetIndex = target.index
            machine.activations = target.taken
        }
        if let barrage = saved.tree?.barrages.first(where: { $0.node == step.node }) {
            machine.barrage = WeaponBarrageProgress(
                done: barrage.done, attacksLeft: barrage.attacksLeft
            )
        }
        if let sandbox = saved.tree?.sandboxes.first(where: { $0.node == step.node }) {
            machine.restoreSlots(of: sandbox)
            if host.startsProcedures {
                machine.restore(sandbox, gone: Set(sandbox.objects.filter { !host.exists($0) }))
            }
        }
        if saved.tree?.done.contains(step.node) == true {
            machine.state = .complete
        }
        allowsConversation = allowsConversation
            || setup.setup.sandbox?.allowsConversation == true
        return PackageRunningLeaf(leaf: leaf, machine: machine, setup: setup)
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
        // A plugin change can shorten the patrol. The place stays inside it.
        pathIndex = min(step.stop, path.count)
        walksBack = step.walksBack
        timer = step.seconds
        if kind == .wait, step.isWaiting {
            state = .waiting
        }
    }
}
