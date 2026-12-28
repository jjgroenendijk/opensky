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

    private static func unloaded() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try coordinator()
        world.offscreenActorList = [resident]
        coordinator.advance()
        return (coordinator, world)
    }

    private static let resident = OffscreenActor(
        key: actor, base: FormID(0x600), place: OffscreenScheduleTests.house
    )

    /// The next update of the Low level, some game seconds later.
    private static func pass(
        _ coordinator: PackageCoordinator, _ world: FakePackageWorld, seconds: Double = 60
    ) {
        let now = world.packageClock?.totalGameSeconds ?? 0
        world.packageClock = GameClock(totalGameSeconds: now + seconds)
        coordinator.advance()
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

    /// A fight that ends stops the walk of a package that went on during the fight.
    @Test func aStoppedWalkIsAskedForAgainWhenThePackageGoesOn() throws {
        let (coordinator, world) = try Self.loaded()
        let action = Self.action(0, [Self.walk])
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        coordinator.advance()
        let goal = try #require(world.moves.last)
        #expect(world.moves.count == 1)

        coordinator.resume(Self.actor)
        coordinator.advance()
        #expect(world.moves.count == 1, "the walk still goes on")

        coordinator.movementSettled(actor: Self.actor, reason: .halt)
        coordinator.advance()
        #expect(world.moves.count == 1, "whoever stopped it decides when it goes on")
        coordinator.movementSettled(actor: Self.actor, reason: .halt)
        coordinator.resume(Self.actor)
        coordinator.advance()
        #expect(world.moves == [goal, goal])

        coordinator.movementSettled(actor: Self.actor, reason: .halt)
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance()
        #expect(world.moves.count == 2, "a fighter that reached its foe did not end the package")
        coordinator.resume(Self.actor)
        coordinator.advance()
        #expect(world.moves == [goal, goal, goal])

        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance()
        let moves = world.moves
        coordinator.resume(Self.actor)
        coordinator.advance()
        #expect(world.moves == moves, "a walk that arrived is not asked for again")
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

    @Test func anUnloadedActorTakesAScenePackageAtOnceAndEndsIt() throws {
        let (coordinator, world) = try Self.unloaded()
        world.offscreenPathPoints = nil
        let action = Self.action(0, [Self.walk])
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        #expect(coordinator.offscreen.runtime?.currentPackage(for: Self.actor)?.package.formID
            == Self.walk)
        for _ in 0 ..< 20 {
            Self.pass(coordinator, world, seconds: 600)
        }
        #expect(coordinator.runOverride(action, actor: Self.actor) == .done)
        #expect(world.scriptEvents.filter { $0 == .end }.count == 1)

        coordinator.clearOverride(owner: action.owner, actor: Self.actor)
        #expect(coordinator.offscreen.runtime?.currentPackage(for: Self.actor)?.package.formID
            == Self.own)
        #expect(world.scriptEvents.last == .change)
        let late = Self.action(1, [Self.morning])
        #expect(coordinator.runOverride(late, actor: Self.actor) == .done, "it is past 12")
    }

    @Test func aScenePackageGoesWithItsActorThroughALoadAndAnUnload() throws {
        let (coordinator, world) = try Self.unloaded()
        let action = Self.action(0, [Self.morning, Self.walk])
        _ = coordinator.runOverride(action, actor: Self.actor)
        Self.pass(coordinator, world)
        // Past 12 a new pick would give the other package.
        world.packageClock = GameClock(hour: 13)
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.morning)
        #expect(coordinator.readout(for: Self.actor)?.override == action.owner)
        #expect(coordinator.offscreen.registered.isEmpty)
        #expect(world.offscreenMoves.isEmpty, "an actor of a scene is not placed")

        world.residents = []
        coordinator.advance(by: 0.5)
        #expect(coordinator.registeredActors.isEmpty)
        #expect(coordinator.offscreen.runtime?.override(for: Self.actor) == action)
        #expect(coordinator.offscreen.runtime?.currentPackage(for: Self.actor)?.package.formID
            == Self.morning)
        coordinator.placeActorsAtPackagePlaces()
        #expect(world.offscreenMoves.isEmpty)
    }

    /// A new session has no package of the old one, and a scene can give its package again.
    @Test(arguments: [true, false])
    func aNewSessionForgetsTheScenePackage(isLoaded: Bool) throws {
        let (coordinator, world) = try isLoaded ? Self.loaded() : Self.unloaded()
        let action = Self.action(0, [Self.walk])
        let other = Self.action(1, [Self.morning])
        for scene in [action, other] {
            #expect(coordinator.runOverride(scene, actor: Self.actor) == .running)
        }
        Self.pass(coordinator, world)
        let events = world.scriptEvents
        coordinator.sessionReplaced()
        #expect(world.scriptEvents == events, "no fragment of the old session runs")
        #expect(coordinator.executions.isEmpty)
        #expect(coordinator.offscreen.runs.isEmpty)
        #expect(!coordinator.isOverrideReplaced(owner: action.owner, actor: Self.actor))

        coordinator.advance()
        let runtime = isLoaded ? coordinator.runtime : coordinator.offscreen.runtime
        #expect(runtime?.override(for: Self.actor) == nil)
        #expect(runtime?.currentPackage(for: Self.actor)?.package.formID == Self.own)
        guard isLoaded else {
            #expect(coordinator.runOverride(other, actor: Self.actor) == .running)
            return
        }
        #expect(coordinator.runOverride(other, actor: Self.actor) == .notSimulated)
        #expect(coordinator.executions.isEmpty, "the actor of the old world runs nothing")
        let residents = world.residents
        world.residents = []
        coordinator.advance()
        world.residents = residents
        coordinator.advance()
        #expect(coordinator.runOverride(other, actor: Self.actor) == .running)
    }

    /// The old actor leaves with its own package, not with the one of the old scene.
    @Test func anActorOfTheOldSessionLeavesWithoutItsScenePackage() throws {
        let (coordinator, world) = try Self.loaded()
        _ = coordinator.runOverride(Self.action(0, [Self.walk]), actor: Self.actor)
        coordinator.sessionReplaced()
        world.residents = []
        world.offscreenActorList = [Self.resident]
        coordinator.advance()
        #expect(coordinator.offscreen.runtime?.override(for: Self.actor) == nil)
        #expect(coordinator.offscreen.runtime?.currentPackage(for: Self.actor)?.package.formID
            == Self.own)
    }

    /// The package stays and its steps wait for the end of the fight.
    @Test func aFightHoldsAScenePackageUp() throws {
        let (coordinator, world) = try Self.loaded()
        let action = Self.action(0, [Self.walk])
        _ = coordinator.runOverride(action, actor: Self.actor)
        let events = world.scriptEvents
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        #expect(coordinator.runOverride(action, actor: Self.actor) == .running)
        #expect(coordinator.readout(for: Self.actor)?.currentPackage == Self.walk)
        world.activity = .free
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.package == Self.walk)
        #expect(world.scriptEvents == events, "the same steps go on")
    }

    /// A body that comes to rest would else count as the end of the walk of a scene step.
    @Test func aDeadActorHasNoScenePackage() throws {
        let (coordinator, world) = try Self.loaded()
        _ = coordinator.runOverride(Self.action(0, [Self.walk]), actor: Self.actor)
        #expect(coordinator.executions[Self.actor] != nil)
        world.activity = .dead
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        let moves = world.moves.count
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        #expect(world.moves.count == moves)
    }

    @Test func anActorNoUpdateListedWaits() throws {
        let (coordinator, world) = try Self.coordinator()
        let action = Self.action(0, [Self.walk])
        #expect(coordinator.runOverride(action, actor: Self.actor) == .notSimulated)
        #expect(world.scriptEvents.isEmpty)
    }
}
