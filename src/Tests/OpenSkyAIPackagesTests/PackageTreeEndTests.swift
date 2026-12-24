// When a package ends, and which branches start again
// (docs/skyrim/ai/package-steps.md#procedure-tree). Synthetic branches only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageTreeEndTests {
    private typealias Tree = PackageProcedureTreeTests

    private var host = FakeTreeHost()

    private static func runner(
        _ branches: [PackageDetails.Branch], seed: UInt64 = 7
    ) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: seed)
    }

    /// `UseMagicRepeat`: the first success ends the package, and the tree runs on.
    @Test mutating func aRepeatingTreeEndsItsPackageOnceAndRunsOn() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 1, repeats: true),
            Tree.procedure("Travel", completes: true)
        ])
        _ = runner.start(host: &host)
        for _ in 0 ..< 3 {
            _ = runner.handle(.arrived, leaf: 1, host: &host)
            #expect(runner.packageEnded)
            #expect(runner.isOver)
            #expect(runner.runningNodes.isEmpty, "the repeat waits for the next update")
            #expect(runner.goOn(host: &host).count == 1)
        }
        #expect(!runner.hasEnded)
    }

    @Test mutating func theEndOfATreeDoesNotEndItsPackage() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.hasEnded)
        #expect(!runner.packageEnded)
        #expect(runner.isOver)
    }

    @Test mutating func aRepeatingStackedBranchStartsAgainInsideATree() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Tree.branch("Stacked", children: 2, repeats: true),
            Tree.procedure("Travel", fails: true),
            Tree.procedure("Travel"),
            Tree.procedure("Wait")
        ])
        _ = runner.start(host: &host)
        for _ in 0 ..< 2 {
            #expect(runner.runningNodes == [3])
            _ = runner.handle(.arrived, leaf: 3, host: &host)
            _ = runner.goOn(host: &host)
        }
        #expect(runner.runningNodes == [3], "it reports no success, so the Wait never starts")
    }

    @Test(arguments: 0 ..< 6)
    func aRepeatingRandomBranchUsesAllItsChildrenBeforeItShufflesAgain(seed: UInt64) throws {
        var host = host
        var runner = try Self.runner([
            Tree.branch("Random", children: 3, repeats: true),
            Tree.procedure("Travel"), Tree.procedure("Travel"), Tree.procedure("Travel")
        ], seed: seed)
        _ = runner.start(host: &host)
        for _ in 0 ..< 2 {
            var used: [Int] = []
            for _ in 0 ..< 3 {
                let node = try #require(runner.runningNodes.first)
                used.append(node)
                _ = runner.handle(.arrived, leaf: node, host: &host)
                _ = runner.goOn(host: &host)
            }
            #expect(used.sorted() == [1, 2, 3])
        }
    }

    /// The branch has the flag, but no repeat of it was seen in the game. Its success also ends
    /// the step that waited for the next update.
    @Test mutating func aSimultaneousBranchDoesNotRepeat() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2, repeats: true),
            Tree.branch("Sequence", children: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel"),
            Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.pending == [1: 1])
        _ = runner.handle(.arrived, leaf: 4, host: &host)
        #expect(runner.hasEnded)
        #expect(runner.runningNodes == [4])
        #expect(runner.goOn(host: &host).map(\.leaf) == [3], "the child before it goes on")
        #expect(runner.runningNodes == [3, 4])
    }

    /// The step after the wait can fail or be passed over.
    @Test mutating func theLastStepsOfASequenceDecideItsEnd() throws {
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 2, repeats: true),
            Tree.procedure("Travel"), Tree.procedure("Wait", fails: true)
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.goOn(host: &host).isEmpty)
        #expect(runner.goOn(host: &host).count == 1, "it starts again")

        var plain = try Self.runner([
            Tree.branch("Sequence", children: 2),
            Tree.procedure("Travel"), Tree.procedure("Wait", fails: true)
        ])
        _ = plain.start(host: &host)
        _ = plain.handle(.arrived, leaf: 1, host: &host)
        _ = plain.goOn(host: &host)
        #expect(plain.hasEnded)
    }

    /// An Acquire goes on at its present entry with what it took, and an attack with its barrage.
    @Test mutating func aChangeOfLevelKeepsTheListAndTheBarrage() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("Acquire", inputs: [2]), Tree.procedure("UseWeapon")
        ])
        host.wanted = 3
        let finds = [0x901, 0x902].map { PackageFind(reference: PackageRuntimeFixture.key($0)) }
        runner.objectLists[2] = finds
        _ = runner.start(host: &host)
        runner.running[1]?.machine.targetIndex = 1
        runner.running[1]?.machine.activations = 1
        runner.running[2]?.machine.barrage.attacksLeft = 3
        _ = runner.changeLevel(host: &host)
        #expect(runner.mover == 2, "both walk again")
        #expect(runner.running[1]?.machine.targetIndex == 1)
        #expect(runner.running[1]?.machine.activations == 1)
        #expect(runner.running[2]?.machine.barrage.attacksLeft == 3)
    }
}
