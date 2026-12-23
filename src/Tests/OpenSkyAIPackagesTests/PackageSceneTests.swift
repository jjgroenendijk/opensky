// The package a scene's action puts on an actor, loaded or not
// (docs/skyrim/dialogue/scene-package-actions.md).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageSceneTests {
    private static let actor = OffscreenScheduleTests.actor
    private static let own = FormID(0x101)
    private static let morning = FormID(0x120)
    private static let walk = FormID(0x121)

    private static func action(_ slot: UInt32, _ packages: [FormID]) -> PackageOverride {
        PackageOverride(
            packages: packages, owner: PackageOverrideOwner(source: FormID(0x4000), slot: slot),
            aliasQuest: nil
        )
    }

    /// The morning walk can run from 8 to 12, and the fake clock starts at 9.
    private static func coordinator() throws -> (PackageCoordinator, FakePackageWorld) {
        let place = [Package.DataInput(index: 0, type: "PLDT", value: .location(
            Package.Location(rawKind: 0, value: 0x700, radius: 0)
        ))]
        let world = FakePackageWorld()
        let packages = try [
            PackageRuntimeFixture.package(id: 0x101, editorID: "Own", procedureNames: ["Wait"]),
            PackageRuntimeFixture.package(
                id: 0x120, editorID: "Morning",
                schedule: PackageFixture.scheduleValue(hour: 8, duration: 240),
                procedureNames: ["Travel"], dataInputs: place
            ),
            PackageRuntimeFixture.package(
                id: 0x121, editorID: "Walk", procedureNames: ["Travel"], dataInputs: place
            )
        ]
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x101])
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }

    private static func loaded() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        return (coordinator, world)
    }

    @Test func aScenePackageStaysWhenItCouldNoLongerBePicked() throws {
        let (coordinator, world) = try Self.loaded()
        let action = Self.action(0, [Self.morning, Self.walk])
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        world.packageClock = GameClock(hour: 13)
        coordinator.advance(by: 20)
        coordinator.evaluate(Self.actor)
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.morning)

        coordinator.clearOverride(owner: action.owner, actor: Self.actor)
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.walk)
    }

    @Test func anActionWithNothingToRunLeavesTheActorItsOwnPackage() throws {
        let (coordinator, world) = try Self.loaded()
        world.packageClock = GameClock(hour: 13)
        let action = Self.action(0, [Self.morning])
        #expect(coordinator.runOverride(action, actor: Self.actor) == .done)
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.own)
        #expect(coordinator.readout(for: Self.actor)?.override == nil)
        #expect(!coordinator.isOverrideReplaced(owner: action.owner, actor: Self.actor))
        #expect(world.scriptEvents == [.begin])
    }

    @Test func anotherActionReplacesThePackage() throws {
        let (coordinator, world) = try Self.loaded()
        let first = Self.action(0, [Self.walk])
        let second = Self.action(1, [Self.morning])
        _ = coordinator.runOverride(first, actor: Self.actor)
        #expect(!coordinator.isOverrideReplaced(owner: first.owner, actor: Self.actor))
        _ = coordinator.runOverride(second, actor: Self.actor)
        #expect(coordinator.isOverrideReplaced(owner: first.owner, actor: Self.actor))
        #expect(!coordinator.isOverrideReplaced(owner: second.owner, actor: Self.actor))

        coordinator.clearOverride(owner: first.owner, actor: Self.actor)
        #expect(!coordinator.isOverrideReplaced(owner: first.owner, actor: Self.actor))
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.morning)
        _ = coordinator.runOverride(first, actor: Self.actor)
        #expect(coordinator.isOverrideReplaced(owner: second.owner, actor: Self.actor))
        #expect(world.scriptEvents.filter { $0 == .begin }.count == 4)
    }
}
