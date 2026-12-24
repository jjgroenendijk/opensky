// What a procedure tree does after a step that failed
// (docs/skyrim/ai/package-steps.md#a-step-that-fails). Synthetic branches only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageStepFailureTests {
    private typealias Tree = PackageProcedureTreeTests

    private var host = FakeTreeHost()

    private static func runner(
        _ branches: [PackageDetails.Branch]
    ) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: 7)
    }

    /// A simultaneous branch of `children` with `PRCB` flag 2.
    private static func all(_ children: UInt32) -> PackageDetails.Branch {
        PackageDetails.Branch(type: "Simultaneous", branchCount: children, rootFlags: 2)
    }

    /// A UseMagic whose act fails.
    private mutating func fail(_ runner: inout PackageTreeRunner, leaf: Int) {
        _ = runner.handle(.arrived, leaf: leaf, host: &host)
        _ = runner.handle(.acted(.failed), leaf: leaf, host: &host)
    }

    @Test mutating func theNextStepFollowsAFailedOne() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Tree.procedure("UseMagic", completes: true), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        fail(&runner, leaf: 1)
        #expect(runner.runningNodes.isEmpty, "the next step waits for the next update")
        #expect(!runner.packageEnded)
        #expect(runner.goOn(host: &host).map(\.leaf) == [2])
    }

    @Test mutating func aFailedLastStepRunsAgainAtEachUpdate() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Tree.procedure("Travel"), Tree.procedure("UseMagic", completes: true)
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        _ = runner.goOn(host: &host)
        for _ in 0 ..< 3 {
            fail(&runner, leaf: 2)
            #expect(!runner.isOver)
            #expect(runner.goOn(host: &host).map(\.leaf) == [2])
        }
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        _ = runner.handle(.acted(.done), leaf: 2, host: &host)
        #expect(runner.packageEnded)
    }

    @Test mutating func aRepeatingSequenceStartsAtItsFirstStepAfterAFailure() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2, repeats: true),
            Tree.procedure("Travel"), Tree.procedure("UseMagic")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        _ = runner.goOn(host: &host)
        fail(&runner, leaf: 2)
        #expect(runner.goOn(host: &host).map(\.leaf) == [1])
    }

    @Test(arguments: ["Sequence", "Stacked", "Random", "Simultaneous"])
    func aBranchWithNoValidChildTriesAgain(type: String) throws {
        var host = host
        var runner = try Self.runner([
            Tree.branch(type, children: 1), Tree.procedure("Travel", fails: true)
        ])
        for _ in 0 ..< 2 {
            #expect(runner.start(host: &host).isEmpty)
            #expect(runner.goOn(host: &host).isEmpty)
            #expect(!runner.hasEnded)
            #expect(runner.goesOn)
        }
        host.passesAll = true
        #expect(runner.goOn(host: &host).map(\.leaf) == [1])
    }

    @Test mutating func aRootWithFalseConditionsTriesAgain() throws {
        var runner = try Self.runner([Tree.procedure("Travel", fails: true)])
        #expect(runner.start(host: &host).isEmpty)
        #expect(runner.goOn(host: &host).isEmpty)
        host.passesAll = true
        #expect(runner.goOn(host: &host).map(\.leaf) == [0])
    }

    /// A failed child ends the branch when the tree goes on after it.
    @Test mutating func aFailedChildEndsASimultaneousBranch() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("Wait"), Tree.procedure("UseMagic"),
            Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        fail(&runner, leaf: 3)
        #expect(runner.runningNodes.isEmpty)
        #expect(runner.goOn(host: &host).map(\.leaf) == [4])
    }

    /// `PRCB` flag 2, as in the Sit and Eat templates.
    @Test mutating func aBranchThatWaitsForAllEndsWithItsLastChild() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Self.all(3),
            Tree.procedure("Sit"), Tree.procedure("Travel"), Tree.procedure("UseMagic"),
            Tree.procedure("Wait")
        ])
        _ = runner.start(host: &host)
        fail(&runner, leaf: 4)
        #expect(runner.runningNodes == [2, 3])
        #expect(runner.retries == [4], "it runs again until the others are finished")
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.runningNodes == [3], "a seated Sit is finished")
        _ = runner.goOn(host: &host)
        _ = runner.handle(.arrived, leaf: 3, host: &host)
        #expect(runner.runningNodes == [4])
        fail(&runner, leaf: 4)
        _ = runner.goOn(host: &host)
        #expect(runner.runningNodes == [5])
    }

    /// It runs again at each update, and only the update in which it goes on reaches the next.
    @Test mutating func aFailedChildHoldsTheOneAfterIt() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("UseMagic"), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        fail(&runner, leaf: 1)
        #expect(runner.runningNodes.isEmpty)
        #expect(runner.goOn(host: &host).map(\.leaf) == [1])
        #expect(runner.runningNodes == [1])
        #expect(runner.handle(.tick(0), leaf: 1, host: &host)
            == [.init(leaf: 2, command: .move(to: [2, 0, 0]))])
        #expect(runner.runningNodes == [1, 2])
    }

    /// The number of casts left does not drop, and the actor does not walk again.
    @Test func aRefusedCastAsksAgainAtTheNextUpdate() {
        var setup = PackageProcedureSetup(kind: .useMagic, center: .zero, destination: .zero)
        setup.selector = Package.Target(rawKind: 1, value: 10, countOrDistance: 0)
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        let cast = machine.handle(.arrived)
        #expect(cast.count == 1)
        #expect(machine.handle(.acted(.retry(afterSeconds: 0))).isEmpty)
        #expect(machine.handle(.tick(0.1)) == cast)

        setup.lacksTarget = true
        var empty = PackageProcedureMachine(setup: setup)
        #expect(empty.start().isEmpty)
        #expect(empty.state == .failed)
    }
}
