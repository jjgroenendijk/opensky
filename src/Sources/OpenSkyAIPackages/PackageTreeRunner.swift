// Runs a package's procedure tree: which procedures run now, and what runs after one
// ends. Branch rules from the Creation Kit wiki page "Category:Package Templates":
// a sequence runs its children in order, a stacked branch its first valid child, a
// random branch one valid child, and a simultaneous branch all of them until one ends.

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
}

extension PackageTreeHost {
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
    enum Outcome: Equatable, Sendable {
        case succeeded
        case failed
    }

    enum Entry: Equatable {
        case running
        case succeeded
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
    /// (docs/skyrim/ai/package-schedules.md#when-a-package-ends).
    var completed = false
    /// A repeatable patrol or orbit with `FNAM` finished its first lap.
    var lapped = false
    /// The branches that go on in the next update, with the child each one starts at.
    var pending: [Int: Int] = [:]
    /// The children a repeating random branch ran since its last shuffle.
    var drawn: [Int: Set<Int>] = [:]
    /// Travel steps that ended with success.
    var travelsEnded = 0
    /// Set once the tree stopped for good.
    var outcome: Outcome?
    /// A procedure failed because the linked reference of its place is not there.
    var lacksPlace = false
    /// The last procedure that ended, for the readout once nothing runs.
    var lastFinished: PackageProcedureMachine?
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
        return running.keys.min().flatMap { running[$0]?.machine } ?? lastFinished
    }

    /// The package ended, though its tree may run on.
    var packageEnded: Bool {
        completed || lapped
    }

    @MainActor
    mutating func start(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        guard running.isEmpty, outcome == nil, !tree.nodes.isEmpty else { return [] }
        let entry = enter(0, host: &host)
        if entry != .running {
            outcome = entry == .succeeded ? .succeeded : .failed
        }
        return drain()
    }

    /// The tree failed for want of a place, so it is not over: it starts again at each
    /// update until the place is there (docs/skyrim/ai/package-schedules.md).
    var awaitsPlace: Bool {
        outcome == .failed && lacksPlace
    }

    var hasEnded: Bool {
        outcome != nil && !awaitsPlace
    }

    /// Nothing is left that holds a "Must Complete" package.
    var isOver: Bool {
        completed || hasEnded
    }

    @MainActor
    mutating func retryPlace(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        guard awaitsPlace else { return [] }
        lacksPlace = false
        outcome = nil
        return start(host: &host)
    }

    /// Feeds one event to one running procedure, then moves the tree on.
    @MainActor
    mutating func handle(
        _ event: PackageProcedureEvent, leaf node: Int, host: inout some PackageTreeHost
    ) -> [PackageTreeCommand] {
        guard let produced = running[node]?.machine.handle(event) else { return [] }
        collect(produced, from: node)
        settle(node, host: &host)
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
        if case let .procedure(leaf) = entry.content {
            return enterLeaf(leaf, host: &host)
        }
        let result = run(node, from: 0, host: &host)
        return result == .succeeded && restarts(node) ? .running : result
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
        return success ? .succeeded : .failed
    }

    /// A step that ends at once is followed in the next update, except a Find.
    @MainActor
    mutating func advanceSequence(
        _ node: Int, from first: Int, host: inout some PackageTreeHost
    ) -> Entry {
        let children = tree.nodes[node].children
        for offset in children.indices.dropFirst(first) {
            cursors[node] = offset
            let result = enter(children[offset], host: &host)
            if result == .running || result == .failed {
                return result
            }
            if result == .succeeded, waitsAfter(children[offset], in: node) {
                return .running
            }
        }
        return .succeeded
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
        live[node] = []
        for child in tree.nodes[node].children {
            switch enter(child, host: &host) {
            case .running:
                live[node, default: []].insert(child)
            case .succeeded:
                stopSubtree(of: node)
                return .succeeded
            case .failed, .skipped:
                continue
            }
        }
        return live[node]?.isEmpty == false ? .running : .failed
    }

    mutating func collect(_ produced: [PackageProcedureCommand], from node: Int) {
        for command in produced {
            if command.isMove {
                mover = node
            }
            commands.append(PackageTreeCommand(leaf: node, command: command))
        }
    }

    mutating func drain() -> [PackageTreeCommand] {
        defer { commands = [] }
        return commands
    }
}
