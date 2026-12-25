// A loaded actor goes on with its package at the step of the save. Synthetic records only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageResumeTests {
    private typealias Tree = PackageProcedureTreeTests

    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let package = FormID(0x130)
    /// The markers after the first one.
    private static let markers: [SIMD3<Float>] = [[20, 0, 0], [30, 0, 0]]

    private let world = FakePackageWorld()

    /// One actor whose only package is a repeatable patrol along three markers.
    private func coordinator() throws -> PackageCoordinator {
        var package = try PackageRuntimeFixture.package(
            id: Self.package.rawValue, editorID: "Patrol", dataInputs: [
                Package.DataInput(index: 0, type: "PTDA", value: .target(
                    Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
                )),
                Package.DataInput(index: 2, type: "CNAM", value: .boolean(true))
            ]
        )
        package.details.branches = try [Tree.procedure("Patrol", inputs: [0, 0xFF, 2])]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.feet = [0, 5000, 0]
        world.patrolPath = [[10, 0, 0]] + Self.markers
        return try PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [
                    0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
                ], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    /// The runs of a guard on its way to the third marker.
    private func savedOnTheWayToTheThirdMarker() throws -> [ReferenceKey: SavedPackageRun] {
        let coordinator = try coordinator()
        coordinator.advance()
        for _ in 0 ..< 2 {
            coordinator.movementSettled(actor: Self.actor, reason: .arrival)
            coordinator.advance(by: 0.1)
        }
        #expect(world.moves.count == 3)
        #expect(Array(world.moves.suffix(2)) == Self.markers)
        return coordinator.savedRuns()
    }

    @Test func aGuardWalksOnToItsMarkerAfterALoad() throws {
        let saved = try savedOnTheWayToTheThirdMarker()
        #expect(saved[Self.actor]?.steps.map(\.stop) == [2])
        let events = world.scriptEvents
        let loaded = try coordinator()
        loaded.sessionReplaced()
        loaded.resumeRuns(saved)
        #expect(loaded.savedRuns() == saved, "a save before the guard comes keeps its place")
        loaded.advance()
        #expect(world.moves.count == 4)
        #expect(world.moves.last == Self.markers[1])
        #expect(world.scriptEvents == events, "the package goes on, so it does not begin")
        loaded.movementSettled(actor: Self.actor, reason: .arrival)
        #expect(world.moves.last == Self.markers[0], "the open chain is walked back")
    }

    /// The guard of the replaced world is still there for a moment.
    @Test func theOldGuardLeavesThePlaceToTheNewOne() throws {
        let saved = try savedOnTheWayToTheThirdMarker()
        let coordinator = try coordinator()
        coordinator.advance()
        coordinator.sessionReplaced()
        coordinator.resumeRuns(saved)
        coordinator.advance(by: 0.1)
        let guards = world.residents
        world.residents = []
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        #expect(coordinator.savedRuns() == saved)
        world.residents = guards
        coordinator.advance(by: 0.1)
        #expect(world.moves.last == Self.markers[1])
        #expect(coordinator.waitingRuns.isEmpty)
    }

    @Test func anotherPackageStartsAsUsual() throws {
        let coordinator = try coordinator()
        coordinator.resumeRuns([Self.actor: SavedPackageRun(
            package: FormID(0x131), steps: [SavedPackageStep(node: 0, stop: 2)]
        )])
        coordinator.advance()
        #expect(world.moves.count == 1)
        #expect(!Self.markers.contains(world.moves[0]))
        #expect(world.scriptEvents == [.begin])
    }

    // MARK: - The tree

    private static func runner(_ branches: [PackageDetails.Branch]) throws -> PackageTreeRunner {
        try PackageTreeRunner(tree: PackageProcedureTree(branches: branches), seed: 7)
    }

    /// The second step runs, so the first does not run again and the third comes after it.
    @Test func aSequenceGoesOnAtItsRunningStep() throws {
        let branches = try [
            Tree.branch("Sequence", children: 2), Tree.procedure("Travel"),
            Tree.branch("Simultaneous", children: 2), Tree.procedure("Travel"),
            Tree.procedure("Wait")
        ]
        var host = FakeTreeHost()
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        let between = try #require(runner.progress(of: Self.package))
        #expect(between.steps.isEmpty)
        #expect(between.branches == [SavedPackageBranch(node: 0, child: 1)])
        _ = runner.goOn(host: &host)
        runner.running[4]?.machine.timer = 4
        let saved = try #require(runner.progress(of: Self.package))
        #expect(saved.steps.map(\.node) == [3, 4])

        for progress in [between, saved] {
            var loaded = try Self.runner(branches)
            let isResumed = loaded.resume(progress, host: &host)
            #expect(isResumed)
            let commands = loaded.changeLevel(host: &host) + loaded.goOn(host: &host)
            #expect(commands == [.init(leaf: 3, command: .move(to: [3, 0, 0]))])
            #expect(loaded.runningNodes == [3, 4])
            #expect(loaded.live == runner.live)
            #expect(loaded.cursors[0] == 1)
        }
        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(loaded.running[4]?.machine.timer == 4)
        #expect(loaded.running[4]?.machine.state == saved.steps[1].expectedState)
    }

    /// A changed plugin can leave a save with steps the tree does not have.
    @Test func aStepTheTreeDoesNotHaveIsNotResumed() throws {
        var host = FakeTreeHost()
        var runner = try Self.runner([
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel")
        ])
        let step = SavedPackageStep(node: 1)
        let runs = [
            SavedPackageRun(package: Self.package, steps: []),
            SavedPackageRun(package: Self.package, steps: [SavedPackageStep(node: 0)]),
            SavedPackageRun(package: Self.package, steps: [SavedPackageStep(node: 9)]),
            SavedPackageRun(
                package: Self.package, steps: [step],
                branches: [SavedPackageBranch(node: 0, child: 5)]
            )
        ]
        for run in runs {
            let isResumed = runner.resume(run, host: &host)
            #expect(!isResumed)
        }
        #expect(runner.running.isEmpty)
        let retry = SavedPackageRun(package: Self.package, steps: [], retries: [1])
        let isResumed = runner.resume(retry, host: &host)
        #expect(isResumed)
        let commands = runner.goOn(host: &host)
        #expect(commands == [.init(leaf: 1, command: .move(to: [1, 0, 0]))])
    }

    /// The actor walks to the second thing it found, and one it took still counts.
    @Test func anAcquireGoesOnToTheSameThing() throws {
        let branches = try [
            Tree.branch("Sequence", children: 2),
            Tree.procedure("Find", inputs: [0, 1, 2]), Tree.procedure("Acquire", inputs: [2])
        ]
        let finds = [
            PackageFind(reference: PackageRuntimeFixture.key(0x901)),
            PackageFind(
                reference: PackageRuntimeFixture.key(0x902), item: FormID(0x40), count: 3,
                place: .openHolder
            )
        ]
        var host = FakeTreeHost()
        host.wanted = 4
        var runner = try Self.runner(branches)
        _ = runner.start(host: &host)
        _ = runner.handle(.acted(.found(finds)), leaf: 1, host: &host)
        _ = runner.goOn(host: &host)
        runner.running[2]?.machine.targetIndex = 1
        runner.running[2]?.machine.activations = 1
        let saved = try #require(runner.progress(of: Self.package))
        #expect(saved.finds.targets == [SavedPackageTarget(node: 2, index: 1, taken: 1)])

        var loaded = try Self.runner(branches)
        let isResumed = loaded.resume(saved, host: &host)
        #expect(isResumed)
        #expect(loaded.objectLists == runner.objectLists)
        let leaves = loaded.changeLevel(host: &host).map(\.leaf)
        #expect(leaves.contains(2))
        let machine = try #require(loaded.running[2]?.machine)
        #expect(machine.targetIndex == 1)
        #expect(machine.activations == 1)
        #expect(machine.setup.finds == finds)
    }

    /// A newer build can write a kind of place that this one does not know.
    @Test func aThingAtAnUnknownPlaceIsLeftOut() throws {
        var host = FakeTreeHost()
        var runner = try Self.runner([Tree.procedure("Acquire", inputs: [2])])
        let key = PackageRuntimeFixture.key(0x901)
        let run = SavedPackageRun(
            package: Self.package, steps: [SavedPackageStep(node: 0)],
            finds: SavedPackageFinds(lists: [2: [
                SavedPackageFind(reference: key, count: 1, place: 200),
                SavedPackageFind(reference: key, count: 2, place: 1)
            ]])
        )
        let isResumed = runner.resume(run, host: &host)
        #expect(isResumed)
        #expect(runner.objectLists[2] == [PackageFind(reference: key, count: 2)])
        for place in PackageFind.Place.allCases {
            #expect(PackageFind.Place(rawValue: place.rawValue) == place)
        }
    }

    @Test func aPackageThatEndedIsNotSaved() throws {
        var host = FakeTreeHost()
        var runner = try Self.runner([Tree.procedure("Travel", completes: true)])
        #expect(runner.progress(of: Self.package) == nil, "it has not started")
        _ = runner.start(host: &host)
        #expect(runner.progress(of: Self.package) != nil)
        _ = runner.handle(.arrived, leaf: 0, host: &host)
        #expect(runner.progress(of: Self.package) == nil)
    }
}

extension SavedPackageStep {
    /// A Wait that stands there goes on standing; any other step starts its walk again.
    fileprivate var expectedState: PackageProcedureState {
        isWaiting ? .waiting : .ready
    }
}
