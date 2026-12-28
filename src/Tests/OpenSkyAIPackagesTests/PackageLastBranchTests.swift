// A Simultaneous branch at the end of a tree runs again as a whole
// (docs/skyrim/ai/package-steps.md#a-last-branch-that-is-simultaneous). Synthetic data only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct PackageLastBranchTests {
    private typealias Tree = PackageProcedureTreeTests

    private var host = FakeTreeHost()
    private static let far = PackageProcedureEvent.repeated(feet: [500, 0, 0], sits: false)

    /// The fake places of the steps lie at (leaf, 0, 0). A step that has seen its actor inside
    /// walks back later.
    private static func inside(_ leaf: Float) -> PackageProcedureEvent {
        .repeated(feet: [leaf, 0, 0], sits: false)
    }

    private static func runner(_ branches: [PackageDetails.Branch]) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: 7)
    }

    /// The step after a finished one keeps its state while it waits, and walks on once the
    /// finished one walks back.
    @Test mutating func theChildAfterAFinishedOneWaitsWithItsState() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 3),
            Tree.procedure("Wait"), Tree.procedure("Travel"), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        #expect(runner.handle(.arrived, leaf: 2, host: &host).isEmpty)
        #expect(runner.hasEnded)
        #expect(runner.runningNodes == [1, 2])
        #expect(runner.held.keys.sorted() == [3])
        #expect(runner.held[3]?.machine.state == .moving)
        #expect(runner.mover == nil)
        _ = runner.handle(Self.inside(2), leaf: 2, host: &host)
        let back = runner.handle(Self.far, leaf: 2, host: &host)
        #expect(back == [
            .init(leaf: 2, command: .move(to: [2, 0, 0])),
            .init(leaf: 3, command: .move(to: [3, 0, 0]))
        ])
        #expect(runner.runningNodes == [1, 2, 3])
        #expect(runner.held.isEmpty)
        #expect(runner.travelsEnded == 1, "nothing started again")
    }

    /// The first child is finished at once, so the next one runs only when that one goes on.
    @Test mutating func aChildThatNeverRanStartsWhenItsTurnComes() throws {
        host.arrived = [2]
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 1),
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel")
        ])
        #expect(runner.start(host: &host).isEmpty)
        #expect(runner.hasEnded)
        #expect(runner.runningNodes == [2])
        #expect(runner.unentered == [3])
        runner.running[2]?.machine.state = .moving
        #expect(runner.handle(.tick(0), leaf: 2, host: &host)
            == [.init(leaf: 3, command: .move(to: [3, 0, 0]))])
        #expect(runner.runningNodes == [2, 3])
        #expect(runner.unentered.isEmpty)
    }

    /// The first success of a step with `FNAM` ends the package, also after the tree is over.
    @Test mutating func aLaterChildCanStillEndThePackage() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("Travel", completes: true), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.hasEnded)
        #expect(!runner.packageEnded)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.packageEnded)
        #expect(runner.runningNodes == [1])
    }

    /// With flag 2 each finished child stays, and none waits for another.
    @Test mutating func aBranchThatWaitsForAllKeepsEveryChild() throws {
        var runner = try Self.runner([
            PackageDetails.Branch(type: "Simultaneous", branchCount: 2, rootFlags: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(!runner.hasEnded)
        #expect(runner.runningNodes == [1, 2])
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.hasEnded)
        #expect(runner.runningNodes == [1, 2])
    }

    /// A nested branch that waits for all is finished only while each of its children is.
    @Test mutating func aNestedBranchHoldsTheNextChildOnceAllAreFinished() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2),
            PackageDetails.Branch(type: "Simultaneous", branchCount: 2, rootFlags: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel"),
            Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 2, host: &host)
        #expect(runner.runningNodes == [2, 3, 4])
        _ = runner.handle(.arrived, leaf: 3, host: &host)
        #expect(runner.runningNodes == [2, 3])
        _ = runner.handle(Self.inside(3), leaf: 3, host: &host)
        _ = runner.handle(Self.far, leaf: 3, host: &host)
        #expect(runner.runningNodes == [2, 3, 4])
    }

    /// The waiting step goes to the other version too, and still waits there.
    @Test mutating func aChangeOfLevelKeepsTheWaitingChild() throws {
        var runner = try Self.runner([
            Tree.branch("Simultaneous", children: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel")
        ])
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.changeLevel(host: &host).isEmpty)
        #expect(runner.runningNodes == [1])
        #expect(runner.held.keys.sorted() == [2])
        #expect(runner.mover == nil)
    }
}
