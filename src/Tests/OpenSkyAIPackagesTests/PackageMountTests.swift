// A ridden mount runs and picks no package until its rider gets off.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageMountTests {
    static let rider = PackageRuntimeFixture.key(0x500)
    static let horse = PackageRuntimeFixture.key(0x400)
    private static let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
    private static let ride = PackageOverride(
        packages: [FormID(0x103)], owner: owner, aliasQuest: nil
    )
    private static let walk = PackageOverride(
        packages: [FormID(0x102)], owner: owner, aliasQuest: nil
    )

    /// A rider and a horse that both have the packages of the test actor.
    static func riding() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.horse = horse
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance()
        #expect(coordinator.executions[horse] != nil)
        #expect(coordinator.runOverride(ride, actor: rider) == .running)
        return (coordinator, world)
    }

    @Test func aRiddenHorseRunsAndPicksNothing() throws {
        let (coordinator, world) = try Self.riding()
        #expect(coordinator.executions[Self.horse] == nil, "its package ends as the ride starts")
        #expect(world.stops.contains(Self.horse))

        world.packageClock = GameClock(hour: 13)
        for _ in 0 ..< 4 {
            coordinator.advance(by: 15)
        }
        coordinator.evaluate(Self.horse)
        #expect(coordinator.executions[Self.horse] == nil)
        #expect(coordinator.readout(for: Self.horse)?.editorID == "Morning", "no new pick")

        #expect(coordinator.runOverride(Self.walk, actor: Self.rider) == .running)
        #expect(world.dismounts == [Self.rider])
        #expect(coordinator.readout(for: Self.horse)?.editorID != "Morning")
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
    }

    /// The mount picks as the dismount starts, and both walk only once the rider is off.
    @Test func nobodyWalksWhileTheRiderGetsOff() throws {
        let (coordinator, world) = try Self.riding()
        world.playsDismount = true
        world.packageClock = GameClock(hour: 13)
        #expect(coordinator.runOverride(Self.walk, actor: Self.rider) == .running)
        #expect(coordinator.readout(for: Self.horse)?.editorID != "Morning")
        let walks = world.movers.count
        for _ in 0 ..< 10 {
            coordinator.advance(by: 0.2)
        }
        #expect(world.movers.count == walks)
        #expect(coordinator.executions[Self.horse] == nil)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(world.dismounts == [Self.rider], "it is asked for once")

        world.ride = .over
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.gettingOff.isEmpty)
        #expect(coordinator.executions[Self.horse] != nil)
        #expect(world.movers.contains(Self.rider))
    }

    /// `Actor.Dismount` takes the rider off while its package still rides.
    @Test func aRiderWalksOnAfterAScriptTookItOff() throws {
        let (coordinator, world) = try Self.riding()
        world.ride = .gettingOff
        coordinator.advance(by: 0.1)
        #expect(coordinator.gettingOff == [Self.rider])
        #expect(!world.movers.contains(Self.rider))
        world.ride = .over
        world.horse = nil
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(world.movers.contains(Self.rider))
        #expect(world.dismounts.isEmpty)
    }

    @Test func aRideOutlastsTheWaitForACell() throws {
        let (coordinator, world) = try Self.riding()
        let residents = world.residents
        world.residents = []
        world.awaitingRebuild = [Self.rider, Self.horse]
        for _ in 0 ..< 20 {
            coordinator.advance(by: 5)
        }
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(coordinator.executions[Self.rider] != nil)
        world.residents = residents
        world.awaitingRebuild = []
        coordinator.advance(by: 0.1)
        #expect(world.dismounts.isEmpty)
        #expect(world.movers == [Self.horse], "the walk goes on and is not asked for again")
    }

    @Test(arguments: [true, false])
    func aDeadRiderOrMountEndsTheRide(isRider: Bool) throws {
        let (coordinator, world) = try Self.riding()
        world.activities[isRider ? Self.rider : Self.horse] = .dead
        world.horse = isRider ? Self.horse : nil
        coordinator.advance(by: 0.1)
        #expect(world.dismounts == [Self.rider])
        #expect(coordinator.mounts.isEmpty)
        #expect((coordinator.executions[Self.horse] != nil) == isRider)
    }

    @Test func aRiderWalksOnWhenItsMountIsUnloaded() throws {
        let (coordinator, world) = try Self.riding()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        world.horse = nil
        coordinator.advance(by: 0.1)
        #expect(world.dismounts == [Self.rider])
        #expect(world.movers == [Self.horse, Self.rider])
    }

    @Test func aHorseIsFreeWhenItsRiderIsUnloaded() throws {
        let (coordinator, world) = try Self.riding()
        world.residents = try [PackageRuntimeFixture.residentActor(0x400, base: 0x600)]
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.executions[Self.horse] != nil)
    }

    /// Patrol packages with static pathing, with and without the horse.
    private static func staticPatrols() throws -> [Package] {
        var template = try PackageRuntimeFixture.package(
            id: 0x110, editorID: "StaticPatrol", procedureNames: ["Patrol"]
        )
        template.details.templateInputs = [
            .init(index: 3, name: "Ride Horse if Possible?"), .init(
                index: 4,
                name: "Static Pathing?"
            )
        ]
        let patrols = try [(UInt32(0x111), true), (0x112, false)].map { id, rides in
            try PackageRuntimeFixture.package(
                id: id, editorID: "Static\(rides)", template: 0x110,
                dataInputs: [Package.DataInput(index: 0, type: "PTDA", value: .target(
                    Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
                ))] + [false, false, rides, true].enumerated().map { index, flag in
                    Package.DataInput(index: Int8(index + 1), type: "CNAM", value: .boolean(flag))
                }
            )
        }
        return [template] + patrols
    }

    private static func patrol(_ package: UInt32) -> PackageOverride {
        PackageOverride(packages: [FormID(package)], owner: owner, aliasQuest: nil)
    }

    @Test func aStaticPatrolTakesItsActorOnTheHorseOnlyAsTheActorIsLoaded() throws {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator(
            with: Self.staticPatrols()
        )
        world.horse = Self.horse
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance()
        #expect(coordinator.runOverride(Self.patrol(0x111), actor: Self.rider) == .running)
        #expect(coordinator.mounts.isEmpty)
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)

        coordinator.startAnew(Self.rider)
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
    }

    @Test func aStaticPatrolAsksNoRiderToGetOff() throws {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator(
            with: Self.staticPatrols()
        )
        world.horse = Self.horse
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance()
        #expect(coordinator.runOverride(Self.ride, actor: Self.rider) == .running)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(coordinator.runOverride(Self.patrol(0x112), actor: Self.rider) == .running)
        coordinator.advance(by: 0.1)
        #expect(world.dismounts.isEmpty)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
    }
}
