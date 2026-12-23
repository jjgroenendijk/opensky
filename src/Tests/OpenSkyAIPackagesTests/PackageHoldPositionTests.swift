// The area a HoldPosition package gives its actor for a fight, which outlives the tree the
// fight drops. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageHoldPositionTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let tower = PackageRuntimeFixture.key(0x501)

    private let world = FakePackageWorld()

    private func coordinator(_ procedure: String) throws -> PackageCoordinator {
        let packages = try [PackageRuntimeFixture.package(
            id: 0x120, editorID: "Hold", procedureNames: [procedure],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 0)
            ))]
        )]
        let actors: [UInt32: ActorBase] = try [
            0x620: PackageRuntimeFixture.actorBase(id: 0x620, packages: [0x120])
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x620)]
        world.placeReference = PackagePlaceReference(key: Self.tower, kind: .other)
        world.positions[Self.tower] = FakePackageWorld.place
        return PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    @Test func itDoesNotWalkAndItsAreaLastsThroughTheFight() throws {
        let coordinator = try coordinator("HoldPosition")
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(world.moves.isEmpty)
        let place = CombatHoldPlace(
            package: FormID(0x120), centre: FakePackageWorld.place, radius: 0,
            reference: Self.tower
        )
        #expect(coordinator.combatHoldPlace(of: Self.actor) == place)
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        world.positions[Self.tower] = [7, 0, 0]
        #expect(coordinator.combatHoldPlace(of: Self.actor)?.centre == [7, 0, 0])
        // The package starts again after the fight, and then the kept area is not needed.
        world.activity = .free
        coordinator.advance(by: 0.1)
        #expect(coordinator.heldPositions.isEmpty)
        #expect(coordinator.combatHoldPlace(of: Self.actor)?.centre == [7, 0, 0])
    }

    @Test func anotherProcedureHoldsNothing() throws {
        let coordinator = try coordinator("Wait")
        coordinator.advance()
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.combatHoldPlace(of: Self.actor) == nil)
        #expect(coordinator.heldPositions.isEmpty)
    }
}
