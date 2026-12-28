// The riders of a loaded save sit on their mounts again, and everybody else stays on foot.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageSavedRideTests {
    private static let rider = PackageMountTests.rider
    private static let horse = PackageMountTests.horse
    private static let rides = PackageOverride(
        packages: [FormID(0x103)], owner: PackageOverrideOwner(source: FormID(0x4000), slot: 0),
        aliasQuest: nil
    )

    /// A loaded save, behind its loading screen, whose two actors have not come yet.
    private static func loaded(
        _ rides: [ReferenceKey: ReferenceKey]
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.horse = horse
        world.isWorldCovered = true
        world.spaces[.player] = .interior(FormID(0x900))
        world.residents = []
        coordinator.advance()
        coordinator.sessionReplaced()
        coordinator.resumeRides(rides)
        return (coordinator, world)
    }

    private static func arrive(
        _ coordinator: PackageCoordinator,
        _ world: FakePackageWorld
    ) throws {
        world.residents = try [0x400, 0x500].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x600)
        }
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
    }

    @Test func aRiderTakesItsSaddleWhenItIsLoaded() throws {
        let (coordinator, world) = try Self.loaded([Self.rider: Self.horse])
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.savedRides() == [Self.rider: Self.horse], "the next save keeps it")
        try Self.arrive(coordinator, world)
        #expect(world.dismounts.isEmpty, "its own package rides nothing, the scene's does")
        #expect(coordinator.runOverride(Self.rides, actor: Self.rider) == .running)
        #expect(coordinator.mounts == [Self.rider: Self.horse])
        #expect(world.savedSeats == [Self.rider])
        #expect(coordinator.savedRides() == [Self.rider: Self.horse])
    }

    @Test func aRiderWithoutItsMountStands() throws {
        let (coordinator, world) = try Self.loaded([Self.rider: Self.horse])
        world.horse = nil
        try Self.arrive(coordinator, world)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.savedRides().isEmpty)
    }

    /// The package rides, but the save says the actor was on foot.
    @Test(arguments: [true, false])
    func onlyANewGamePutsAnArrivingActorInTheSaddle(isSave: Bool) throws {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.horse = Self.horse
        world.isWorldCovered = true
        coordinator.sessionReplaced()
        if isSave {
            coordinator.resumeRides([:])
        }
        var entries = coordinator.instantEntries
        world.spaces[.player] = .interior(FormID(0x900))
        entries.note([Self.rider], world: world)
        #expect(entries.actors == [Self.rider], "a seat is still taken at once")
        #expect(entries.mountsAtOnce(Self.rider) != isSave)
        entries.finish(Self.rider)
        #expect(!entries.mountsAtOnce(Self.rider))
    }

    @Test(arguments: [true, false])
    func anUnloadedRiderKeepsItsMountUnlessItIsDisabled(isDisabled: Bool) throws {
        let (coordinator, world) = try PackageMountTests.riding()
        let place = OffscreenPlace(
            location: .interior(FormID(0x900)), worldspace: nil, point: .zero
        )
        if !isDisabled {
            world.offscreenActorList = [
                OffscreenActor(key: Self.rider, base: FormID(0x600), place: place)
            ]
        }
        world.residents = []
        coordinator.advance(by: 0.1)
        #expect(coordinator.mounts.isEmpty)
        #expect(coordinator.savedRides() == (isDisabled ? [:] : [Self.rider: Self.horse]))
        guard !isDisabled else { return }

        coordinator.offscreen.move(Self.rider, to: place, world: world)
        #expect(world.offscreenMoves.suffix(2).map(\.actor) == [Self.rider, Self.horse])
        try Self.arrive(coordinator, world)
        #expect(world.savedSeats == [Self.rider])
        #expect(coordinator.mounts == [Self.rider: Self.horse])
    }

    @Test func aRiderThatGetsOffIsNotSaved() throws {
        let (coordinator, world) = try PackageMountTests.riding()
        #expect(coordinator.savedRides() == [Self.rider: Self.horse])
        world.ride = .gettingOff
        coordinator.advance(by: 0.1)
        #expect(coordinator.savedRides().isEmpty)
    }
}
