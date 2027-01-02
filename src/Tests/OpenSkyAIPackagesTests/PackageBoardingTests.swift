// A loaded actor walks to its horse, plays the mount clip, and then rides its package.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageBoardingTests {
    private static let rider = PackageMountTests.rider
    private static let horse = PackageMountTests.horse
    private static let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
    private static let place = PackageMountPlace(
        mount: horse, point: SIMD3(500, 0, 0),
        zones: PackageMountPlace.zones(
            at: SIMD3(500, 60, 10), heading: .pi / 2, boxSize: SIMD2(63.64, 206.58)
        )
    )

    private static func package(_ id: UInt32) -> PackageOverride {
        PackageOverride(packages: [FormID(id)], owner: owner, aliasQuest: nil)
    }

    /// The rider has just asked for the first path of a package that rides.
    private static func walking() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.horse = horse
        world.mountPlace = place
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance()
        #expect(coordinator.runOverride(package(0x103), actor: rider) == .running)
        return (coordinator, world)
    }

    /// The rider stands on its place and puts its weapon away.
    private static func mounting() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try walking()
        coordinator.movementSettled(actor: rider, reason: .giveUp)
        #expect(world.boarders == [rider])
        return (coordinator, world)
    }

    @Test func theActorWalksToItsHorseAndTheHorseWalksThePackage() throws {
        let (coordinator, world) = try Self.walking()
        #expect(world.movers.last == Self.rider)
        #expect(world.moves.last == Self.place.point)
        #expect(world.facingRequests.last == true)
        #expect(world.stops.contains(Self.horse), "the horse drops its path once")
        #expect(coordinator.executions[Self.horse] != nil, "its package goes on")

        world.turnLeft = 1
        coordinator.movementSettled(actor: Self.rider, reason: .arrival)
        #expect(world.boarders.isEmpty, "it turns first")
        world.turnLeft = 0
        coordinator.advance(by: 0.1)
        #expect(world.boarders == [Self.rider])
        #expect(coordinator.mounts.isEmpty)
        world.ride = .gettingOn
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(coordinator.executions[Self.horse] == nil, "the clip holds the horse")
        let walks = world.movers.count
        coordinator.advance(by: 0.1)
        #expect(world.movers.count == walks, "nobody walks during the clip")

        world.ride = .riding
        coordinator.advance(by: 0.1)
        #expect(coordinator.boardings.isEmpty)
        #expect(world.movers.last == Self.horse)
        #expect(world.moves.last != Self.place.point)
    }

    /// The example of docs/skyrim/world/npc-riding.md#the-walk-round-the-mount.
    @Test func theWalkGoesRoundTheBodyOfTheHorse() throws {
        let (_, world) = try Self.walking()
        let limits = try #require(world.limits.last)
        #expect(limits.ignoredActor == Self.horse)
        #expect(!limits.allowsPartial)
        #expect(limits.zones.map(\.radius) == [63.64, 63.64, 63.64])
        let areHard = limits.zones.allSatisfy { $0.isHard && $0.cost == 63.64 }
        #expect(areHard)
        let centres: [SIMD3<Float>] = [
            SIMD3(500, 60, 10), SIMD3(571.47, 60, 10), SIMD3(428.53, 60, 10)
        ]
        for (zone, centre) in zip(limits.zones, centres) {
            #expect(simd_distance(zone.start, centre) < 0.01)
        }
        let small = PackageMountPlace.zones(at: .zero, heading: 0, boxSize: SIMD2(20, 30))
        #expect(small.map(\.radius) == [32], "a small body has one zone")
    }

    @Test func anActorBesideItsHorseDoesNotWalk() throws {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.horse = Self.horse
        world.mountPlace = Self.place
        world.positions[Self.rider] = SIMD3(455, 0, 300)
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance()
        #expect(coordinator.runOverride(Self.package(0x103), actor: Self.rider) == .running)
        #expect(world.boarders == [Self.rider])
        #expect(world.moves.last != Self.place.point)
    }

    @Test func aWalkThatWasStoppedIsAskedForAgain() throws {
        let (coordinator, world) = try Self.walking()
        let walks = world.movers.count
        coordinator.movementSettled(actor: Self.rider, reason: .halt)
        coordinator.advance(by: 0.1)
        #expect(world.movers.count == walks + 1)
        #expect(world.moves.last == Self.place.point)
    }

    /// The goal and the test are those of the start, so a horse that is gone changes nothing.
    @Test func theGoalStaysWhereItWas() throws {
        let (coordinator, world) = try Self.walking()
        world.mountPlace = nil
        world.horse = nil
        coordinator.movementSettled(actor: Self.rider, reason: .halt)
        coordinator.advance(by: 0.1)
        #expect(world.moves.last == Self.place.point)
        coordinator.movementSettled(actor: Self.rider, reason: .giveUp)
        #expect(world.boarders == [Self.rider])
    }

    /// Somebody else took the horse, or no clip could start.
    @Test func aHorseThatCanNoLongerBeMountedIsLeft() throws {
        let (coordinator, world) = try Self.mounting()
        world.ride = .over
        world.horse = nil
        world.mountPlace = nil
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.boardings.isEmpty)
        #expect(world.movers.last == Self.rider)
        #expect(world.moves.last != Self.place.point, "the package goes on on foot")
    }

    /// With the horse still free the whole start runs again.
    @Test func aClipThatFailsStartsTheWalkAgain() throws {
        let (coordinator, world) = try Self.mounting()
        world.ride = .over
        coordinator.advance(by: 0.1)
        #expect(coordinator.boardings[Self.rider]?.step == .walking)
        #expect(world.moves.last == Self.place.point)
    }

    @Test func anotherPackageWaitsForTheRide() throws {
        let (coordinator, world) = try Self.walking()
        #expect(coordinator.runOverride(Self.package(0x102), actor: Self.rider) == .running)
        coordinator.advance(by: 0.1)
        #expect(coordinator.boardings[Self.rider] != nil)
        coordinator.movementSettled(actor: Self.rider, reason: .giveUp)
        #expect(world.boarders == [Self.rider])
        world.ride = .gettingOn
        coordinator.advance(by: 0.1)
        #expect(world.dismounts.isEmpty)
        world.ride = .riding
        coordinator.advance(by: 0.1)
        #expect(world.dismounts == [Self.rider])
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
    }

    @Test(arguments: [PackageActorActivity.dead, .fighting], [true, false])
    func aFightOrDeathEndsTheWay(activity: PackageActorActivity, isMounting: Bool) throws {
        let (coordinator, world) = try isMounting ? Self.mounting() : Self.walking()
        world.activities[Self.rider] = activity
        coordinator.advance(by: 0.1)
        #expect(coordinator.boardings.isEmpty)
        #expect(coordinator.mounts.isEmpty)
        #expect(world.dismounts.isEmpty == !isMounting)
        #expect(coordinator.executions[Self.horse] != nil)
    }

    @Test func aHorseThatDiesDuringTheClipDropsItsRider() throws {
        let (coordinator, world) = try Self.mounting()
        world.ride = .gettingOn
        coordinator.advance(by: 0.1)
        world.activities[Self.horse] = .dead
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(world.dismounts == [Self.rider])
    }

    @Test func nobodyElseTakesTheHorseForEightSeconds() throws {
        let (coordinator, world) = try Self.walking()
        #expect(coordinator.mountsClaimed(besides: Self.horse) == [Self.horse])
        coordinator.advance(by: 7.9)
        #expect(coordinator.mountsClaimed(besides: Self.horse) == [Self.horse])
        coordinator.advance(by: 0.2)
        #expect(coordinator.mountsClaimed(besides: Self.horse).isEmpty)
        #expect(!coordinator.holdsDeath(of: Self.rider))
        #expect(coordinator.boardings[Self.rider]?.step == .walking, "the walk goes on")
        #expect(world.dismounts.isEmpty)
    }

    @Test func neitherDiesFromTheWalkUntilTheRiderSits() throws {
        let (coordinator, world) = try Self.walking()
        #expect(coordinator.holdsDeath(of: Self.rider))
        #expect(coordinator.holdsDeath(of: Self.horse))
        coordinator.movementSettled(actor: Self.rider, reason: .giveUp)
        world.ride = .riding
        coordinator.advance(by: 0.1)
        #expect(!coordinator.holdsDeath(of: Self.rider))
        world.ride = .gettingOff
        coordinator.advance(by: 0.1)
        #expect(coordinator.holdsDeath(of: Self.horse))
        world.horse = nil
        world.mountPlace = nil
        world.ride = .over
        coordinator.advance(by: 0.1)
        #expect(!coordinator.holdsDeath(of: Self.horse))
    }

    @Test func aFightThatStopsTheWalkLeavesTheMark() throws {
        let (coordinator, world) = try Self.walking()
        world.activities[Self.rider] = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.boardings.isEmpty)
        #expect(coordinator.holdsDeath(of: Self.rider))
        coordinator.advance(by: 8)
        #expect(!coordinator.holdsDeath(of: Self.rider))
    }

    /// With its model just loaded the actor is in the saddle, near its horse or not.
    @Test func anArrivingActorIsInTheSaddleAtOnce() throws {
        let (coordinator, world) = try Self.walking()
        coordinator.startAnew(Self.rider)
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(coordinator.boardings.isEmpty)
        #expect(world.ride == .riding)
    }
}
