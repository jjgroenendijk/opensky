// A running sandbox package asks the world what is free and reserves the seat it picks.
// Synthetic records only.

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
struct PackageCoordinatorSandboxTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let chair = PackageRuntimeFixture.key(0x900)
    private static let seat = PackageSeat(
        furniture: chair, index: 0,
        seat: FurnitureSeat(
            position: SIMD3(100, 0, 0), heading: 0,
            animationType: FurnitureSeat.sitAnimation, keyword: nil
        )
    )

    @Test func aSandboxReservesASeatFromTheOfferAndWalksToIt() throws {
        let packages = try [
            PackageRuntimeFixture.package(
                id: 0x130, editorID: "Lounge", procedureNames: ["Sandbox"]
            )
        ]
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
        ]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        // Many seats, so the weighted pick takes a seat and not the wander entry.
        world.sandboxOffers = (0 ..< 500).map {
            .seat(
                furniture: Self.chair, index: $0, animation: FurnitureSeat.sitAnimation,
                isSpecial: false
            )
        }
        world.sandboxSeat = Self.seat
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )

        coordinator.advance()

        #expect(world.sandboxRequests.map(\.actor) == [Self.actor])
        #expect(world.reservedSeats.map(\.furniture) == [Self.chair])
        #expect(world.moves.last == Self.seat.seat.root)

        coordinator.apply(
            [PackageTreeCommand(leaf: 0, command: .eat)], actor: Self.actor, endsBefore: 0
        )
        #expect(world.meals == [Self.actor])
    }

    @Test func anEaterAsksUntilItsIdlePlays() throws {
        let packages = try [
            PackageRuntimeFixture.package(
                id: 0x130, editorID: "Lounge", procedureNames: ["Sandbox"]
            )
        ]
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
        ]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        coordinator.advance()
        try coordinator.startStandingMeal(of: Self.actor)
        world.mealIdle = .waits
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.meals.count == 2)
        world.mealIdle = .plays
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.meals.count == 3)
    }
}

extension PackageCoordinator {
    /// Puts the actor's running sandbox in a long standing meal whose idle has not played.
    func startStandingMeal(of actor: ReferenceKey) throws {
        let leaf = try #require(executions[actor]?.runner.running.keys.first)
        executions[actor]?.runner.running[leaf]?.machine.state = .sandboxing(.eatStanding)
        executions[actor]?.runner.running[leaf]?.machine.sandbox.hoursLeft = 100
    }
}
