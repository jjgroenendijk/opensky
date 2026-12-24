// The procedure tree read from a flat branch list, and the runner's branch rules:
// sequence, stacked, random, simultaneous, repeat, `FNAM`, and find output.
// Synthetic branches only.

@testable import OpenSkyAIPackages
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

/// Passes every condition but the marker one, and walks each leaf to its node index.
@MainActor
struct FakeTreeHost: PackageTreeHost {
    static let failing: UInt16 = 999
    /// How many things an Acquire wants.
    var wanted = 1
    var passesAll = false
    /// The leaves that stand in their place already.
    var arrived: Set<Int> = []

    func passes(_ conditions: [Condition]) -> Bool {
        passesAll || !conditions.contains { $0.functionIndex == Self.failing }
    }

    func setup(
        for leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]]
    ) -> PackageLeafSetup {
        var setup = PackageProcedureSetup(
            kind: leaf.kind, center: .zero, destination: SIMD3(Float(leaf.node), 0, 0)
        )
        setup.selector = Package.Target(rawKind: 2, value: 10, countOrDistance: 0)
        setup.activationCount = wanted
        setup.walks = !arrived.contains(leaf.node)
        let list = leaf.inputIndexes.first.flatMap(\.self)
        setup.finds = list.flatMap { objectLists[$0] } ?? []
        setup.targets = setup.finds.map(\.reference)
        return PackageLeafSetup(setup: setup, seat: leaf.kind == .sit ? Self.seat : nil)
    }

    static let seat = PackageSeat(
        furniture: .plugin(name: "seat.esm", objectID: 10), index: 1,
        seat: FurnitureSeat(position: [1, 0, 0], heading: 0, animationType: 1, keyword: nil)
    )
}

@MainActor
struct PackageProcedureTreeTests {
    static let item = PackageRuntimeFixture.key(0x900)

    static func procedure(
        _ name: String, inputs: [UInt8] = [], completes: Bool = false, fails: Bool = false
    ) throws -> PackageDetails.Branch {
        try PackageDetails.Branch(
            type: "Procedure", conditionList: conditions(fails: fails), procedureType: name,
            successCompletesPackage: completes, dataInputIndexes: inputs
        )
    }

    static func branch(
        _ type: String, children: UInt32, repeats: Bool = false
    ) -> PackageDetails.Branch {
        PackageDetails.Branch(type: type, branchCount: children, rootFlags: repeats ? 1 : 0)
    }

    private static func conditions(fails: Bool) throws -> ConditionList {
        var list = ConditionList()
        if fails {
            let marker = ConditionEvaluatorFixture.field(functionIndex: FakeTreeHost.failing)
            try list.decode(field: marker)
        }
        return list
    }

    private static func runner(_ branches: [PackageDetails.Branch]) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: 7)
    }

    @Test func aFlatListBuildsItsTreeInPreOrder() throws {
        let tree = try PackageProcedureTree(branches: [
            Self.branch("Sequence", children: 2),
            Self.procedure("Travel", inputs: [0, 0xFF]),
            Self.branch("Stacked", children: 2),
            Self.procedure("Sit"),
            Self.procedure("Wait")
        ])
        #expect(tree.nodes.map(\.children) == [[1, 2], [], [3, 4], [], []])
        #expect(tree.nodes.map(\.parent) == [nil, 0, 0, 2, 2])
        #expect(tree.leaves.map(\.kind) == [.travel, .sit, .wait])
        #expect(tree.leaves.first?.inputIndexes == [0, nil])
    }

    @Test func aMalformedListThrows() {
        #expect(throws: PackageTreeError.truncated(branch: 0)) {
            try PackageProcedureTree(branches: [
                Self.branch("Sequence", children: 2),
                Self.procedure("Travel")
            ])
        }
        #expect(throws: PackageTreeError.trailingBranches(count: 1)) {
            try PackageProcedureTree(branches: [
                Self.procedure("Travel"),
                Self.procedure("Wait")
            ])
        }
        #expect(throws: PackageTreeError.unknownBranchType("Loop")) {
            try PackageProcedureTree(branches: [Self.branch("Loop", children: 0)])
        }
    }

    /// The next step starts in the next update.
    @Test func aSequenceRunsItsChildrenInOrder() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 2),
            Self.procedure("Travel"),
            Self.procedure("Travel", completes: true)
        ])
        var host = FakeTreeHost()
        #expect(runner.start(host: &host) == [.init(leaf: 1, command: .move(to: SIMD3(1, 0, 0)))])
        #expect(runner.handle(.arrived, leaf: 1, host: &host).isEmpty)
        #expect(!runner.packageEnded)
        #expect(runner.goOn(host: &host)
            == [.init(leaf: 2, command: .move(to: SIMD3(2, 0, 0)))])
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.hasEnded)
        #expect(runner.packageEnded)
    }

    /// The shopkeeper template: walk to the shop, unlock its doors, then sandbox.
    @Test func aShopkeeperUnlocksAfterItsWalk() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 3),
            Self.procedure("Travel"),
            Self.procedure("UnlockDoors"),
            Self.branch("Simultaneous", children: 2),
            Self.procedure("Sandbox"),
            Self.procedure("KeepAnEyeOn")
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        let unlock = runner.goOn(host: &host)
        #expect(unlock.contains(.init(
            leaf: 2, command: .act(.setDoorsLocked(false, center: .zero, radius: 0))
        )))
    }

    @Test func aStackedBranchRunsItsFirstValidChild() throws {
        var runner = try Self.runner([
            Self.branch("Stacked", children: 2),
            Self.procedure("Travel", fails: true),
            Self.procedure("Wait")
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        #expect(runner.runningNodes == [2])
    }

    @Test func aRandomBranchPicksOnlyAValidChild() throws {
        for seed: UInt64 in 0 ..< 8 {
            var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
                Self.branch("Random", children: 2),
                Self.procedure("Travel", fails: true),
                Self.procedure("Wait")
            ]), seed: seed)
            var host = FakeTreeHost()
            _ = runner.start(host: &host)
            #expect(runner.runningNodes == [2])
        }
    }

    /// A failed child with nothing after its branch leaves the others running; the first
    /// success ends the branch.
    /// Nothing follows the branch, so its finished child stays and the ones before it go on.
    @Test func aSimultaneousBranchEndsWhenOneChildSucceeds() throws {
        var runner = try Self.runner([
            Self.branch("Simultaneous", children: 3),
            Self.procedure("Wait"),
            Self.procedure("UseIdleMarker"),
            Self.procedure("Travel")
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        #expect(runner.runningNodes == [1, 2, 3])
        _ = runner.handle(.arrived, leaf: 3, host: &host)
        #expect(runner.runningNodes == [1, 2, 3])
        #expect(runner.hasEnded)
        _ = runner.handle(.movementFailed, leaf: 2, host: &host)
        #expect(runner.runningNodes == [1], "a failed child is finished, so the next one waits")
    }

    @Test func aRepeatingRootStartsAgain() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 1, repeats: true),
            Self.procedure("Travel")
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        #expect(runner.handle(.arrived, leaf: 1, host: &host).isEmpty)
        #expect(runner.goOn(host: &host)
            == [.init(leaf: 1, command: .move(to: SIMD3(1, 0, 0)))])
        #expect(!runner.packageEnded)
        #expect(!runner.hasEnded)
    }

    /// The sit ends the package in the step that asks to sit, so the seat outlives it.
    @Test func aSitThatCompletesThePackageKeepsItsSeat() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 1),
            Self.procedure("Sit", completes: true)
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        #expect(runner.handle(.arrived, leaf: 1, host: &host) == [.init(leaf: 1, command: .sit)])
        #expect(runner.hasEnded)
        #expect(runner.runningNodes == [1], "its last step stays")
        #expect(runner.finishedSeats[1] == FakeTreeHost.seat)
    }

    /// A sit never completes alone, but a seated sit hands over to the next step of
    /// its sequence: the perch-then-shout dragon template relies on it.
    @Test func aSeatedSitHandsOverToTheNextSequenceStep() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 2),
            Self.procedure("Sit"),
            Self.procedure("Shout", completes: true)
        ])
        var host = FakeTreeHost()
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        _ = runner.goOn(host: &host)
        #expect(runner.running[1] == nil)
        #expect(runner.running[2] != nil)

        var lone = try Self.runner([Self.branch("Sequence", children: 1), Self.procedure("Sit")])
        _ = lone.start(host: &host)
        _ = lone.handle(.arrived, leaf: 1, host: &host)
        #expect(lone.running[1] != nil)
        #expect(!lone.hasEnded)
    }

    /// Find fills its output list, and the acquire after it picks up what was found.
    @Test func aFindHandsWhatItFoundToTheNextProcedure() throws {
        var runner = try Self.runner([
            Self.branch("Sequence", children: 2),
            Self.procedure("Find", inputs: [0, 1, 2]),
            Self.procedure("Acquire", inputs: [2], completes: true)
        ])
        var host = FakeTreeHost()
        let find = PackageFind(reference: Self.item)
        #expect(runner.start(host: &host).map(\.leaf) == [1])
        _ = runner.handle(.acted(.found([find])), leaf: 1, host: &host)
        #expect(runner.objectLists[2] == [find])
        for event in [PackageProcedureEvent.arrived, .faced] {
            _ = runner.handle(event, leaf: 2, host: &host)
        }
        #expect(runner.handle(.tick(1), leaf: 2, host: &host)
            == [.init(leaf: 2, command: .act(.take(find)))])
        _ = runner.handle(.acted(.activated(count: 1)), leaf: 2, host: &host)
        #expect(runner.hasEnded)
    }
}
