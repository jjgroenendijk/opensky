// The FlightGrab procedure: what it asks of the flight, and what ends it at each process level
// (docs/skyrim/world/dragon-grab.md#the-end).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageGrabTests {
    private typealias Bench = OffscreenBench

    private static let dragon = PackageRuntimeFixture.key(0x500)
    private static let victim = PackageRuntimeFixture.key(0x701)

    private func run(flies: Bool = true) throws -> (PackageCoordinator, FakePackageWorld) {
        var package = try PackageRuntimeFixture.package(
            id: 0x120, editorID: "Grab", procedureNames: ["FlightGrab"],
            dataInputs: [
                Package.DataInput(index: 0, type: "SingleRef", value: Bench.target(0x701)),
                Package.DataInput(index: 1, type: "Bool", value: .boolean(true))
            ]
        )
        var branch = PackageDetails.Branch(
            type: "Procedure", procedureType: "FlightGrab", dataInputIndexes: [0, 1]
        )
        branch.successCompletesPackage = true
        package.details.branches = [branch]
        let (coordinator, world) = try PackageCoordinatorTests.coordinator(with: [package])
        world.flies = flies
        world.targetReference = Self.victim
        world.positions[Self.victim] = SIMD3(5000, 0, 0)
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [package.formID], owner: owner, aliasQuest: nil)
        #expect(coordinator.runOverride(override, actor: Self.dragon) == .running)
        return (coordinator, world)
    }

    private func serial(_ coordinator: PackageCoordinator) -> Int? {
        guard case let .grab(grab)? = coordinator.flightTarget(of: Self.dragon) else { return nil }
        return grab.serial
    }

    private func progress(_ coordinator: PackageCoordinator) -> PackageOverrideProgress? {
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        return coordinator.runOverride(
            PackageOverride(packages: [FormID(0x120)], owner: owner, aliasQuest: nil),
            actor: Self.dragon
        )
    }

    @Test func aFlyerCatchesItsTargetAndIsDone() throws {
        let (coordinator, world) = try run()
        #expect(coordinator.flightTarget(of: Self.dragon)
            == .grab(PackageGrab(target: Self.victim, skipsLandTests: true, serial: 1)))
        #expect(world.moves.isEmpty)
        coordinator.advance(by: 0.1)
        #expect(serial(coordinator) == 1, "one order")
        coordinator.flightArrived(Self.dragon)
        #expect(progress(coordinator) != .running)
    }

    /// The step fails and runs again, which is a new order.
    @Test func aLostTargetFailsItOutsideTheClips() throws {
        let (coordinator, world) = try run()
        world.flightPhase = .acting
        world.lostGrabTargets = [Self.victim]
        coordinator.advance(by: 0.1)
        let runner = { coordinator.executions[Self.dragon]?.runner.running.values.first?.machine }
        #expect(runner()?.state == .moving)
        world.flightPhase = .cruising
        coordinator.advance(by: 0.1)
        #expect(runner()?.state != .moving || serial(coordinator) != 1)
    }

    @Test func anActorThatCannotFlyDoesNothing() throws {
        let (coordinator, world) = try run(flies: false)
        for _ in 0 ..< 5 {
            coordinator.advance(by: 0.1)
        }
        #expect(world.moves.isEmpty)
        #expect(coordinator.flightTarget(of: Self.dragon) == nil)
        #expect(progress(coordinator) == .running)
    }

    // MARK: - The low levels

    private static func offscreen(flies: Bool = true) -> OffscreenBench {
        var bench = Bench(
            .flightGrab,
            [Bench.target(0x701)],
            place: Bench.outside(3000, near: .actor)
        )
        bench.world.flies = flies
        bench.world.targetReference = Self.victim
        bench.start()
        return bench
    }

    /// 3,000 units at 2,000 a second.
    @Test func withoutItsBodyItFliesThereAndTheTargetDies() {
        var bench = Self.offscreen()
        #expect(bench.update() == nil)
        #expect(bench.world.actions.isEmpty)
        #expect(bench.update() == .success)
        #expect(bench.world.actions == [.kill(Self.victim)])
        #expect(bench.here.point.x == 3000)
    }

    @Test func withoutItsBodyALostTargetFailsIt() {
        var bench = Self.offscreen()
        bench.world.lostGrabTargets = [Self.victim]
        #expect(bench.update() == .failure)
        var walker = Self.offscreen(flies: false)
        #expect(walker.update(after: 60) == nil)
        #expect(walker.kind == .stays)
        #expect(walker.world.actions.isEmpty)
    }
}
