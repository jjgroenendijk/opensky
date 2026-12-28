// The package of an actor that lies knocked down stands still until the actor is up
// (docs/skyrim/physics/ragdoll.md#the-walk-and-the-package).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageFallenTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let walk = PackageOverride(
        packages: [FormID(0x102)], owner: PackageOverrideOwner(source: FormID(0x4000), slot: 0),
        aliasQuest: nil
    )

    private static func standing() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        return (coordinator, world)
    }

    @Test func theHourAndThePickCountWaitForTheGetUp() throws {
        let (coordinator, world) = try Self.standing()
        world.fallen = [Self.actor]
        world.packageClock = GameClock(hour: 13)
        coordinator.advance(by: 20)
        #expect(coordinator.readout(for: Self.actor)?.editorID == "Morning")
        world.fallen = []
        coordinator.advance(by: 0.1)
        #expect(coordinator.readout(for: Self.actor)?.editorID == "Fallback")
    }

    @Test func aScriptPicksForAnActorThatLiesAndTheStepWaits() throws {
        let (coordinator, world) = try Self.standing()
        world.fallen = [Self.actor]
        coordinator.advance(by: 0.1)
        let old = coordinator.executions[Self.actor]?.package
        world.packageClock = GameClock(hour: 13)
        coordinator.evaluate(Self.actor)
        #expect(coordinator.readout(for: Self.actor)?.editorID == "Fallback")
        #expect(coordinator.executions[Self.actor]?.package == old)
        world.fallen = []
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.package != old)
    }

    @Test func aWalkThatWasHaltedBeforeTheFallIsAskedForAgain() throws {
        let (coordinator, world) = try Self.standing()
        #expect(coordinator.runOverride(Self.walk, actor: Self.actor) == .running)
        let asked = world.moves.count
        coordinator.movementSettled(actor: Self.actor, reason: .halt)
        world.fallen = [Self.actor]
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == asked)
        world.fallen = []
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == asked + 1)
    }

    @Test func aDeadActorThatLiesRunsNoPackage() throws {
        let (coordinator, world) = try Self.standing()
        world.fallen = [Self.actor]
        world.activity = .dead
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor] == nil)
    }
}
