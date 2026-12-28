// Runs a package's procedure tree: which procedures run now, and what runs after one
// ends. Branch rules from the Creation Kit wiki page "Category:Package Templates":
// a sequence runs its children in order, a stacked branch its first valid child, a
// random branch one valid child, and a simultaneous branch all of them until one ends, or
// until all have. A failed step is finished like any other
// (docs/skyrim/ai/package-steps.md#a-step-that-fails).

public import OpenSkyConditions
import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the runner asks of the session: branch conditions and leaf setups.
@MainActor
protocol PackageTreeHost {
    mutating func passes(_ conditions: [Condition]) -> Bool
    /// False while the actor runs the cheap versions, which start nothing by themselves.
    var startsProcedures: Bool { get }
    func setup(for leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]])
        -> PackageLeafSetup
    /// Whether the world has this object of a saved sandbox list.
    func exists(_ reference: ReferenceKey) -> Bool
}

extension PackageTreeHost {
    func exists(_: ReferenceKey) -> Bool {
        true
    }

    var startsProcedures: Bool {
        true
    }
}

/// A command from one running procedure.
nonisolated struct PackageTreeCommand: Equatable, Sendable {
    let leaf: Int
    let command: PackageProcedureCommand
}

nonisolated public struct PackageRunningLeaf: Equatable, Sendable {
    let leaf: PackageProcedureLeaf
    var machine: PackageProcedureMachine
    public let setup: PackageLeafSetup
}

nonisolated public struct PackageTreeRunner: Equatable, Sendable {
    enum Entry: Equatable {
        case running
        case succeeded
        /// It failed, and something after it goes on.
        case failed
        case skipped
    }

    public let tree: PackageProcedureTree
    /// The procedures running now, by leaf node.
    public internal(set) var running: [Int: PackageRunningLeaf] = [:]
    /// The leaf whose walk the mover runs.
    public internal(set) var mover: Int?
    /// What finds found, by the object-list input they fill.
    var objectLists: [Int8: [PackageFind]] = [:]
    /// A sandbox with Allow Conversation started: the package takes random conversations
    /// from then on.
    var allowsConversation = false
    /// A step with `FNAM` succeeded in this run of the package
    /// (docs/skyrim/ai/package-steps.md#when-a-package-ends).
    var completed = false
    /// The branches that go on in the next update, with the child each one starts at.
    var pending: [Int: Int] = [:]
    /// The failed steps with nothing after them. Each runs again in the next update.
    var retries: Set<Int> = []
    /// The steps that succeeded with nothing after them. Each stays and is tested again.
    var kept: Set<Int> = []
    /// The steps of a last Simultaneous branch that wait behind a finished child, as they were.
    var held: [Int: PackageRunningLeaf] = [:]
    /// The children of that branch that wait and never ran.
    var unentered: Set<Int> = []
    /// The children a repeating random branch ran since its last shuffle.
    var drawn: [Int: Set<Int>] = [:]
    /// Travel steps that ended with success.
    var travelsEnded = 0
    /// The tree is over: only its last step still runs, and it is tested again at each update.
    var hasEnded = false
    /// The last procedure that ended.
    var lastStep: PackageRunningLeaf?
    /// The seats of ended procedures, by node. A sit that completes its package ends
    /// in the same step that asks to sit, so the sit reads its seat here.
    var finishedSeats: [Int: PackageSeat] = [:]
    var cursors: [Int: Int] = [:]
    var live: [Int: Set<Int>] = [:]
    var random: ConditionRandom
    var commands: [PackageTreeCommand] = []

    public init(tree: PackageProcedureTree, seed: UInt64) {
        self.tree = tree
        random = ConditionRandom(seed: seed)
    }

    /// The machine the readout shows: the walking one, else any running one.
    var primary: PackageProcedureMachine? {
        if let mover, let leaf = running[mover] {
            return leaf.machine
        }
        return running.keys.min().flatMap { running[$0]?.machine } ?? lastStep?.machine
    }

    /// The package ended, though its tree may run on.
    var packageEnded: Bool {
        completed
    }

    @MainActor
    mutating func start(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        guard running.isEmpty, !goesOn, !hasEnded, !tree.nodes.isEmpty else { return [] }
        switch enter(0, host: &host) {
        case .running: break
        case .skipped: retries.insert(0)
        case .succeeded, .failed: end()
        }
        balance(host: &host)
        return drain()
    }

    /// A step, a repeat, or a failed step waits for the next update.
    var goesOn: Bool {
        !pending.isEmpty || !retries.isEmpty
    }

    /// Nothing is left that holds a "Must Complete" package.
    var isOver: Bool {
        completed || hasEnded
    }

    /// Feeds one event to one running procedure, then moves the tree on.
    @MainActor
    mutating func handle(
        _ event: PackageProcedureEvent, leaf node: Int, host: inout some PackageTreeHost
    ) -> [PackageTreeCommand] {
        guard take(event, leaf: node) else { return drain() }
        return moveOn(from: node, host: &host)
    }

    /// Feeds one event to one running procedure, and reads no condition. True when the tree
    /// has to move on.
    mutating func take(_ event: PackageProcedureEvent, leaf node: Int) -> Bool {
        guard let produced = running[node]?.machine.handle(event) else { return false }
        collect(produced, from: node)
        return finished(node) != nil || kept.contains(node) || needsBalance
    }

    @MainActor
    mutating func moveOn(
        from node: Int, host: inout some PackageTreeHost
    ) -> [PackageTreeCommand] {
        settle(node, host: &host)
        balance(host: &host)
        return drain()
    }

    /// The running leaves, in node order, so a tick visits them deterministically.
    var runningNodes: [Int] {
        running.keys.sorted()
    }

    public var runningMachines: [PackageProcedureMachine] {
        runningNodes.compactMap { running[$0]?.machine }
    }

    @MainActor
    mutating func enter(_ node: Int, host: inout some PackageTreeHost) -> Entry {
        let entry = tree.nodes[node]
        guard entry.conditions.isEmpty || host.passes(entry.conditions) else { return .skipped }
        let result = if case let .procedure(leaf) = entry.content {
            enterLeaf(leaf, host: &host)
        } else {
            run(node, from: 0, host: &host)
        }
        return finish(node, result, host: &host)
    }

    /// What a node that ended means for the tree: it may start again, now or as a failed step
    /// with nothing after it.
    @MainActor
    mutating func finish(_ node: Int, _ result: Entry, host: inout some PackageTreeHost) -> Entry {
        switch result {
        case .running, .skipped: result
        case .succeeded: restarts(node) ? .running : .succeeded
        case .failed: restarts(node) ? .running : fail(node, host: &host)
        }
    }

    /// Runs a branch. A sequence starts at its child `first`.
    @MainActor
    mutating func run(_ node: Int, from first: Int, host: inout some PackageTreeHost) -> Entry {
        switch tree.nodes[node].content {
        case .branch(.sequence): advanceSequence(node, from: first, host: &host)
        case .branch(.stacked): enterStacked(node, host: &host)
        case .branch(.random): enterRandom(node, host: &host)
        case .branch(.simultaneous): enterSimultaneous(node, host: &host)
        case .procedure: .failed
        }
    }

    @MainActor
    private mutating func enterStacked(_ node: Int, host: inout some PackageTreeHost) -> Entry {
        for child in tree.nodes[node].children {
            let result = enter(child, host: &host)
            if result != .skipped {
                return result
            }
        }
        return .failed
    }

    @MainActor
    private mutating func enterLeaf(
        _ leaf: PackageProcedureLeaf, host: inout some PackageTreeHost
    ) -> Entry {
        let setup = host.setup(for: leaf, objectLists: objectLists)
        var machine = PackageProcedureMachine(setup: setup.setup)
        let produced = host.startsProcedures ? machine.start() : []
        if setup.setup.sandbox?.allowsConversation == true {
            allowsConversation = true
        }
        running[leaf.node] = PackageRunningLeaf(leaf: leaf, machine: machine, setup: setup)
        collect(produced, from: leaf.node)
        guard let success = finished(leaf.node) else { return .running }
        retire(leaf.node)
        completed = completed || (success && leaf.completesPackage)
        if success {
            keepLast(leaf.node, host: &host)
        }
        return success ? .succeeded : .failed
    }

    /// A step that ends at once is followed in the next update, except a Find.
    @MainActor
    mutating func advanceSequence(
        _ node: Int, from first: Int, host: inout some PackageTreeHost
    ) -> Entry {
        let children = tree.nodes[node].children
        var hasRun = first > 0
        for offset in children.indices.dropFirst(first) {
            cursors[node] = offset
            let result = enter(children[offset], host: &host)
            guard result != .running else { return .running }
            guard result != .skipped else { continue }
            hasRun = true
            if waitsAfter(children[offset], in: node, failed: result == .failed) {
                return .running
            }
        }
        return hasRun ? .succeeded : .failed
    }

    /// A repeating random branch runs each child once before it shuffles again.
    @MainActor
    private mutating func enterRandom(_ node: Int, host: inout some PackageTreeHost) -> Entry {
        let valid = tree.nodes[node].children.filter {
            let conditions = tree.nodes[$0].conditions
            return conditions.isEmpty || host.passes(conditions)
        }
        guard !valid.isEmpty else { return .failed }
        var left = valid.filter { drawn[node]?.contains($0) != true }
        if left.isEmpty {
            drawn[node] = nil
            left = valid
        }
        let pick = left[Int(random.next() % UInt64(left.count))]
        if tree.nodes[node].repeats {
            drawn[node, default: []].insert(pick)
        }
        return enter(pick, host: &host)
    }

    @MainActor
    private mutating func enterSimultaneous(
        _ node: Int, host: inout some PackageTreeHost
    ) -> Entry {
        let children = tree.nodes[node].children
        live[node] = Set(children)
        unentered.subtract(children)
        var hasRun = false
        for (offset, child) in children.enumerated() {
            let result = enter(child, host: &host)
            guard result != .running else { continue }
            live[node]?.remove(child)
            guard result != .skipped else { continue }
            hasRun = true
            if !tree.nodes[node].waitsForAll {
                if isFollowed(node, countsLive: false, host: &host) {
                    stopSubtree(of: node)
                } else {
                    unentered.formUnion(children.dropFirst(offset + 1))
                }
                return .succeeded
            }
        }
        guard live[node]?.isEmpty == true else { return .running }
        return hasRun ? .succeeded : .failed
    }

    mutating func collect(_ produced: [PackageProcedureCommand], from node: Int) {
        for command in produced {
            if command.isMove {
                mover = node
                forgetWalks()
            }
            commands.append(PackageTreeCommand(leaf: node, command: command))
        }
    }

    mutating func drain() -> [PackageTreeCommand] {
        defer { commands = [] }
        return commands
    }
}
