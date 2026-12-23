// The Eat procedure and its two inputs (docs/skyrim/ai/sandbox.md#the-eat-procedure).

@testable import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct EatProcedureTests {
    private static let stew = FormID(0x41)
    private static let anyFood = Package.Target(rawKind: 2, value: 15, countOrDistance: 0)
    private static let named = Package.Target(rawKind: 1, value: 0x41, countOrDistance: 0)

    private static func setup(
        food: Package.Target?, createsFood: Bool?
    ) -> PackageProcedureSetup {
        var values: [Int8: Package.DataValue] = [:]
        values[0] = food.map { .target($0) }
        values[1] = createsFood.map { .boolean($0) }
        return PackageProcedureInputs(
            leaf: PackageProcedureLeaf(node: 0, kind: .eat, inputIndexes: [0, 1]), values: values,
            objectLists: [:], start: .zero, seed: 1
        ).build(resolver: NoPlaces()).setup
    }

    private struct NoPlaces: PackageInputResolving {
        func place(of _: Package.Location) -> PackagePlace? {
            nil
        }

        func reference(of _: Package.Target) -> ReferenceKey? {
            nil
        }

        func position(of _: ReferenceKey) -> SIMD3<Float>? {
            nil
        }

        func patrolPath(from _: Package.Target) -> [SIMD3<Float>]? {
            nil
        }

        func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
            nil
        }
    }

    /// The machine asks at each update, and the idle runtime answers an actor that eats
    /// already. It never ends by itself.
    @Test(arguments: [nil, true])
    func aCreatedFoodIsAskedForUntilThePackageEnds(createsFood: Bool?) {
        for (food, meal) in [
            (Self.anyFood, PackageMeal.defaultFood), (Self.named, .form(Self.stew))
        ] {
            var machine = PackageProcedureMachine(
                setup: Self.setup(food: food, createsFood: createsFood)
            )
            #expect(machine.start() == [.eat(meal)])
            #expect(machine.handle(.eats).isEmpty)
            #expect(machine.handle(.tick(100)) == [.eat(meal)])
            #expect(machine.state == .eating)
            _ = machine.handle(.noFood)
            #expect(machine.state == .failed)
        }
    }

    @Test func aRealFoodIsUsedUpOnce() {
        var machine = PackageProcedureMachine(
            setup: Self.setup(food: Self.anyFood, createsFood: false)
        )
        #expect(machine.start() == [.takeFood(Self.anyFood)])
        #expect(machine.handle(.tick(0.1)) == [.takeFood(Self.anyFood)], "it could not eat yet")
        #expect(machine.handle(.foodTaken(Self.stew)) == [.eat(.form(Self.stew))])
        #expect(machine.handle(.foodTaken(Self.stew)).isEmpty)
        #expect(machine.handle(.tick(0.1)) == [.eat(.form(Self.stew))])
    }

    @Test func anEatWithoutAFoodFails() {
        let reference = Package.Target(rawKind: 0, value: 0x500, countOrDistance: 0)
        for food in [nil, reference] {
            var machine = PackageProcedureMachine(
                setup: Self.setup(food: food, createsFood: nil)
            )
            #expect(machine.start().isEmpty)
            #expect(machine.state == .failed)
        }
    }

    /// The coordinator hands the item the actor used up back to its machine.
    @Test func theCoordinatorEatsTheItemItTook() throws {
        var package = try PackageRuntimeFixture.package(
            id: 0x120, editorID: "EatStew", procedureNames: ["Eat"],
            dataInputs: [
                Package.DataInput(index: 0, type: "PTDA", value: .target(Self.anyFood)),
                Package.DataInput(index: 1, type: "CNAM", value: .boolean(false))
            ]
        )
        package.details.branches = [PackageDetails.Branch(
            type: "Procedure", procedureType: "Eat", dataInputIndexes: [0, 1]
        )]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.foodTake = .notYet
        let actor = try PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x120])
        let coordinator = PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x610: actor], leveledActors: [:])
            ), conditionFunctions: .standard
        ))
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.eaten.isEmpty)
        world.foodTake = .took(Self.stew)
        coordinator.advance(by: 0.1)
        #expect(world.eaten == [.form(Self.stew)])
        coordinator.stopStandingMeals()
        #expect(world.endedActivities == [.eatStanding])
    }
}
