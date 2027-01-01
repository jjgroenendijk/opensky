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

        // Its entry hangs, and it walks to the seat again.
        world.feet = Self.seat.seat.root
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        #expect(world.seatings == [Self.seat])
        let walks = world.moves.count
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == walks + 1)
        #expect(world.reservedSeats.count == 1, "the seat is still its own")

        coordinator.apply(
            [PackageTreeCommand(leaf: 0, command: .eat(.defaultFood))], actor: Self.actor,
            endedBefore: false
        )
        #expect(world.meals == [Self.actor])
    }

    /// A sandbox near an input's reference looks for company round that reference.
    @Test func theSandboxPlaceNamesTheKindOfItsReference() throws {
        var package = try PackageRuntimeFixture.package(
            id: 0x130, editorID: "Lounge", procedureNames: ["Sandbox"],
            dataInputs: [
                Package.DataInput(index: 0, type: "PLDT", value: .location(
                    Package.Location(rawKind: 11, value: 11, radius: 300)
                )),
                Package.DataInput(index: 11, type: "PTDA", value: .target(
                    Package.Target(rawKind: 0, value: 0x900, countOrDistance: 0)
                ))
            ]
        )
        package.details.branches = try [
            PackageProcedureTreeTests.procedure("Sandbox", inputs: [0])
        ]
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
        ]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.targetReference = Self.chair
        world.referenceKinds[Self.chair] = .furniture
        world.positions[Self.chair] = SIMD3(700, 0, 0)
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        #expect(coordinator.sandboxPlace(of: Self.actor) == nil)
        coordinator.advance()
        #expect(coordinator.sandboxPlace(of: Self.actor) == PackagePlace(
            point: SIMD3(700, 0, 0), radius: 300,
            reference: PackagePlaceReference(key: Self.chair, kind: .furniture)
        ))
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
