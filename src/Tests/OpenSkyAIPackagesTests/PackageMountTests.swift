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
        coordinator.advance(by: 0.1)
        #expect(world.dismounts == [Self.rider])
        #expect(coordinator.mounts.isEmpty)
        #expect((coordinator.executions[Self.horse] != nil) == isRider)
    }

    @Test func aRiderWalksOnWhenItsMountIsUnloaded() throws {
        let (coordinator, world) = try Self.riding()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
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
}
