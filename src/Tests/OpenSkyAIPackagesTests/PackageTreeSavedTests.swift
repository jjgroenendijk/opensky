// What a save keeps of a procedure tree besides its running steps. Synthetic branches only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PackageTreeSavedTests {
    private typealias Tree = PackageProcedureTreeTests

    private static let package = FormID(0x130)

    private static func runner(_ branches: [PackageDetails.Branch]) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: 7)
    }

    /// The package ended, and its last step stays until the actor picks again.
    @Test func aPackageThatEndedStaysOver() throws {
        var host = FakeTreeHost()
        let branches = try [Tree.procedure("Travel", completes: true)]
        var runner = try Self.runner(branches)
        #expect(runner.progress(of: Self.package) == nil, "it has not started")
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 0, host: &host)
        let saved = try #require(runner.progress(of: Self.package))
        #expect(saved.tree?.isCompleted == true)
        #expect(saved.tree?.done == [0])
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(loaded.isOver)
        let commands = loaded.changeLevel(host: &host)
        #expect(commands.isEmpty)
        #expect(loaded.progress(of: Self.package) == saved)
    }

    /// The first step is done and stays, and the Travel after it waits.
    @Test func aStepBehindAFinishedOneGoesOnWaiting() throws {
        var host = FakeTreeHost()
        let branches = try [
            Tree.branch("Simultaneous", children: 2), Tree.procedure("Travel"),
            Tree.procedure("Travel")
        ]
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(Set(runner.held.keys) == [2])
        let saved = try #require(runner.progress(of: Self.package))
        #expect(saved.tree?.held.map(\.node) == [2])
        #expect(saved.tree?.kept == [1])
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(Set(loaded.held.keys) == [2])
        let commands = loaded.changeLevel(host: &host)
        #expect(commands.isEmpty)
        #expect(Set(loaded.held.keys) == [2])
        #expect(loaded.runningNodes == [1])
        #expect(loaded.hasEnded == runner.hasEnded)
    }

    /// A Random runs each child once before it shuffles again, also over a load.
    @Test func aRandomBranchKnowsWhatItRan() throws {
        var host = FakeTreeHost()
        let branches = try [
            Tree.branch("Random", children: 3, repeats: true), Tree.procedure("Travel"),
            Tree.procedure("Travel"), Tree.procedure("Travel")
        ]
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        let first = try #require(runner.runningNodes.first)
        _ = runner.handle(.arrived, leaf: first, host: &host)
        let saved = try #require(runner.progress(of: Self.package))
        #expect(saved.tree?.drawn == [0: [first]])
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        var ran = [first]
        for _ in 0 ..< 2 {
            _ = loaded.goOn(host: &host)
            let next = try #require(loaded.runningNodes.first)
            ran.append(next)
            _ = loaded.handle(.arrived, leaf: next, host: &host)
        }
        #expect(ran.sorted() == [1, 2, 3])
    }

    /// A tree with one more step is another package now.
    @Test func aTreeOfAnotherSizeStartsAnew() throws {
        var host = FakeTreeHost()
        var runner = try Self.runner([Tree.procedure("Travel")])
        _ = runner.start(host: &host)
        let saved = try #require(runner.progress(of: Self.package))
        var changed = try Self.runner([
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel")
        ])
        let isResumed = changed.resume(saved, host: &host)
        #expect(!isResumed)
    }

    /// The count of barrages and of attacks goes on.
    @Test func aUseWeaponKeepsItsCounts() throws {
        var host = FakeTreeHost()
        let branches = try [Tree.procedure("UseWeapon")]
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        let barrage = WeaponBarrageProgress(done: 2, attacksLeft: 1)
        runner.running[0]?.machine.barrage = barrage
        let saved = try #require(runner.progress(of: Self.package))
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(loaded.running[0]?.machine.barrage == barrage)
    }

    /// A host that knows of no missing object leaves the saved list of a sandbox whole.
    @Test func aSandboxKeepsTheListOfItsSave() throws {
        var host = FakeTreeHost()
        let branches = try [Tree.procedure("Sandbox")]
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        let offers: [SandboxOffer] = [
            .idleMarker(.plugin(name: "marker.esm", objectID: 0x901), position: [200, 0, 0])
        ]
        runner.running[0]?.machine.sandbox.offers = offers
        let saved = try #require(runner.progress(of: Self.package))
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(loaded.running[0]?.machine.sandbox.offers == offers)
    }
}
