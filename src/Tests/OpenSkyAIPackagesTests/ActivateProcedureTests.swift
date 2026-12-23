// The Activate procedure: it counts "Number to Activate" across a repeating tree, waits
// out the activate action at an ordinary target, and sits in a furniture target.
// docs/skyrim/ai/activate-procedure.md. Synthetic branches only.

@testable import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

/// Gives every Activate leaf one target, the count, and a seat when it is furniture.
@MainActor
private struct ActivateHost: PackageTreeHost {
    let count: Int
    let furniture: Bool

    func passes(_: [Condition]) -> Bool {
        true
    }

    func setup(
        for leaf: PackageProcedureLeaf, objectLists _: [Int8: [PackageFind]]
    ) -> PackageLeafSetup {
        var setup = PackageProcedureSetup(
            kind: leaf.kind, center: .zero, destination: SIMD3(100, 0, 0)
        )
        setup.targets = [ActivateProcedureTests.rail]
        setup.activationCount = count
        setup.sitsInTarget = furniture
        return PackageLeafSetup(setup: setup, seat: furniture ? Self.seat : nil)
    }

    static let seat = PackageSeat(
        furniture: ActivateProcedureTests.rail, index: 0,
        seat: FurnitureSeat(position: [100, 0, 0], heading: 0, animationType: 1, keyword: nil)
    )
}

/// Names the rail for any target, and gives it a seat only when it is furniture.
@MainActor
private struct RailResolver: PackageInputResolving {
    let furniture: Bool

    func place(of _: Package.Location) -> PackagePlace? {
        nil
    }

    func reference(of _: Package.Target) -> ReferenceKey? {
        ActivateProcedureTests.rail
    }

    func position(of _: ReferenceKey) -> SIMD3<Float>? {
        SIMD3(100, 0, 0)
    }

    func patrolPath(from _: Package.Target) -> [SIMD3<Float>]? {
        nil
    }

    func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
        furniture ? ActivateHost.seat : nil
    }
}

@MainActor
struct ActivateProcedureTests {
    static let rail = PackageRuntimeFixture.key(0x950)

    /// `ActivateSpecialFurniture`: a repeating Sequence round one Activate.
    private static func runner() throws -> PackageTreeRunner {
        try PackageTreeRunner(
            tree: PackageProcedureTree(branches: [
                PackageDetails.Branch(type: "Sequence", branchCount: 1, rootFlags: 1),
                PackageDetails.Branch(
                    type: "Procedure", conditionList: ConditionList(), procedureType: "Activate",
                    successCompletesPackage: false, dataInputIndexes: [0, 2]
                )
            ]),
            seed: 3
        )
    }

    private static func commands(_ tagged: [PackageTreeCommand]) -> [PackageProcedureCommand] {
        tagged.map(\.command)
    }

    /// Each start counts anew, so a repeating tree uses an ordinary target again and again.
    @Test func aRepeatingTreeActivatesAgain() throws {
        var host = ActivateHost(count: 1, furniture: false)
        var runner = try Self.runner()
        let walk = [PackageProcedureCommand.move(to: SIMD3(100, 0, 0))]
        #expect(Self.commands(runner.start(host: &host)) == walk)
        #expect(Self.commands(runner.handle(.arrived, leaf: 1, host: &host)) == [.stop])
        #expect(runner.handle(.tick(5), leaf: 1, host: &host).isEmpty, "it still turns")
        #expect(Self.commands(runner.handle(.faced, leaf: 1, host: &host)) == [
            .playActivate(Self.rail)
        ], "the action plays first")
        #expect(runner.handle(.tick(0.5), leaf: 1, host: &host).isEmpty)
        #expect(Self.commands(runner.handle(.tick(0.5), leaf: 1, host: &host)) == [
            .act(.activate(Self.rail))
        ])
        let after = runner.handle(.acted(.activated(count: 1)), leaf: 1, host: &host)
        #expect(after.isEmpty)
        #expect(Self.commands(runner.goOn(host: &host)) == walk, "one use in each update")
        #expect(!runner.packageEnded, "a repeat never ends the package")
        #expect(runner.outcome == nil)
    }

    /// The use of furniture counts only once the actor sits.
    @Test func aFurnitureTargetIsUsedOnceTheActorSits() {
        var setup = PackageProcedureSetup(kind: .activate, center: .zero, destination: [100, 0, 0])
        setup.targets = [Self.rail]
        setup.sitsInTarget = true
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        #expect(!machine.hasReachedArea([0, 0, 0]), "furniture is walked to its marker")
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.awaitsSeat)
        #expect(machine.activations == 0)
        #expect(machine.handle(.seated).isEmpty)
        #expect(machine.activations == 1)
        #expect(machine.state == .seated)
    }

    /// 300 units across and 200 in height.
    @Test func anOrdinaryTargetIsReachedFromADistance() {
        var setup = PackageProcedureSetup(kind: .activate, center: .zero, destination: [1000, 0, 0])
        setup.targets = [Self.rail]
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        #expect(machine.hasReachedArea([700, 0, 200]))
        #expect(!machine.hasReachedArea([690, 0, 0]))
        #expect(!machine.hasReachedArea([1000, 0, 201]))
        #expect(machine.facingPoint == nil)
        _ = machine.handle(.arrived)
        #expect(machine.facingPoint == [1000, 0, 0])
    }

    private static func activate(
        _ machine: inout PackageProcedureMachine, _ result: PackageActionResult
    ) -> [PackageProcedureCommand] {
        for event in [PackageProcedureEvent.arrived, .faced, .tick(1)] {
            _ = machine.handle(event)
        }
        return machine.handle(.acted(result))
    }

    /// An activation takes the stack of its target from the count, and a refused one takes
    /// one. The next target is the next entry that is still there, and it gets no walk, no
    /// action, and no wait. Without a next entry the procedure fails.
    @Test func aCountGoesOnWithTheNextEntryOfTheList() {
        var setup = PackageProcedureSetup(kind: .activate, center: .zero, destination: [100, 0, 0])
        setup.targets = [Self.rail, Self.rail, Self.rail]
        setup.targetPoints = [[100, 0, 0], nil, [500, 0, 0]]
        setup.activationCount = 5
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        #expect(Self.activate(&machine, .activated(count: 3)).isEmpty)
        #expect(machine.activations == 3)
        #expect(machine.targetIndex == 2)
        #expect(machine.handle(.tick(0.01)) == [.act(.activate(Self.rail))])
        #expect(machine.handle(.acted(.failed)).isEmpty)
        #expect(machine.activations == 4)
        #expect(machine.state == .failed)
        setup.activationCount = 1
        var single = PackageProcedureMachine(setup: setup)
        _ = single.start()
        _ = Self.activate(&single, .activated(count: 9))
        #expect(single.activations == 1)
        #expect(single.state == .complete)
    }

    private static func walking(
        to target: PackageActivateTarget?, count: Int = 1
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .activate, center: .zero, destination: [1000, 0, 0])
        setup.targets = [rail]
        setup.activateTargets = [target]
        setup.activationCount = count
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        return machine
    }

    /// A light of radius 256 with an `XRDS` of 50 is reached from 606 and 506 units.
    @Test func aLightIsReachedFromFartherAway() {
        let machine = Self.walking(to: PackageActivateTarget(extraReach: 306))
        #expect(machine.hasReachedArea([394, 0, 506]))
        #expect(!machine.hasReachedArea([393, 0, 0]))
        #expect(!machine.hasReachedArea([1000, 0, 507]))
    }

    /// The walk is planned again past 0.75 of the reach, and never past more than 300.
    @Test func theWalkFollowsATargetThatMoves() {
        var machine = Self.walking(to: PackageActivateTarget())
        #expect(machine.handle(.targetMoved([1225, 0, 0])).isEmpty)
        #expect(!machine.hasReachedArea([900, 0, 0]), "the reach follows it at once")
        #expect(machine.handle(.targetMoved([1226, 0, 0])) == [.move(to: [1226, 0, 0])])
        var light = Self.walking(to: PackageActivateTarget(extraReach: 1000))
        #expect(light.handle(.targetMoved([1300, 0, 0])).isEmpty)
        #expect(light.handle(.targetMoved([1301, 0, 0])) == [.move(to: [1301, 0, 0])])
    }

    /// An actor gets no action and no wait. It is tried on each update, and its first
    /// success ends the procedure, whatever the count.
    @Test func anActorTargetIsTriedUntilItSucceeds() {
        var machine = Self.walking(to: PackageActivateTarget(isActor: true), count: 3)
        _ = machine.handle(.arrived)
        let act = [PackageProcedureCommand.act(.activate(Self.rail))]
        #expect(machine.handle(.faced) == act)
        for refusal in [PackageActionResult.failed, .retry(afterSeconds: 0)] {
            #expect(machine.handle(.acted(refusal)).isEmpty)
            #expect(machine.handle(.tick(0.01)) == act)
        }
        #expect(machine.activations == 0)
        _ = machine.handle(.acted(.activated(count: 1)))
        #expect(machine.state == .complete)
    }

    @Test func aCountOfZeroDoesNothing() {
        var setup = PackageProcedureSetup(kind: .activate, center: .zero, destination: [100, 0, 0])
        setup.targets = [Self.rail]
        setup.activationCount = 0
        var machine = PackageProcedureMachine(setup: setup)
        #expect(machine.start().isEmpty)
        #expect(machine.state == .complete)
    }

    /// The coordinator turns the actor before the wait of the activate action.
    @Test func theActorTurnsToItsTargetBeforeItActivatesIt() throws {
        var package = try PackageRuntimeFixture.package(
            id: 0x120, editorID: "PullRail", procedureNames: ["Activate"],
            dataInputs: [Package.DataInput(index: 0, type: "PTDA", value: .target(
                Package.Target(rawKind: 0, value: 0x950, countOrDistance: 0)
            ))]
        )
        package.details.branches = [PackageDetails.Branch(
            type: "Procedure", procedureType: "Activate", dataInputIndexes: [0]
        )]
        let world = FakePackageWorld()
        world.targetReference = Self.rail
        world.positions = [Self.rail: SIMD3(100, 0, 0)]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.turnLeft = 1
        let actor = try PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x120])
        let coordinator = PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x610: actor], leveledActors: [:])
            ), conditionFunctions: .standard
        ))
        for _ in 0 ..< 3 {
            coordinator.advance(by: 1)
        }
        #expect(world.actions.isEmpty, "it still turns")
        world.turnLeft = 0.01
        coordinator.advance(by: 1)
        coordinator.advance(by: 1)
        #expect(world.actions == [.activate(Self.rail)])
        #expect(world.activateActions == [Self.rail])
    }

    @Test func numberToActivateIsTheSecondParameter() {
        #expect(PackageProcedureParameters.table[.activate]?.count == 1)
    }

    private static func inputs(count: Package.DataValue, furniture: Bool) -> PackageLeafSetup {
        PackageProcedureInputs(
            leaf: PackageProcedureLeaf(node: 1, kind: .activate, inputIndexes: [0, 2]),
            values: [
                0: .target(Package.Target(rawKind: 0, value: 0x950, countOrDistance: 0)),
                2: count
            ],
            objectLists: [:], start: .zero, seed: 1
        ).build(resolver: RailResolver(furniture: furniture))
    }

    @Test func theInputsSetTheCountAndTheSeatOfAFurnitureTarget() {
        let rail = Self.inputs(count: .integer(2), furniture: false)
        #expect(rail.setup.activationCount == 2)
        #expect(!rail.setup.sitsInTarget)
        let bench = Self.inputs(count: .integer(1), furniture: true)
        #expect(bench.setup.sitsInTarget)
        #expect(bench.seat == ActivateHost.seat)
        #expect(!Self.inputs(count: .integer(0), furniture: true).setup.sitsInTarget)
    }
}
