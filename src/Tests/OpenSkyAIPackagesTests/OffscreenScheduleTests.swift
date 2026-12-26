// Persistent actors no loaded cell holds keep their schedules: the update rhythm, where each
// update puts them, and the package shell that runs the pass. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct OffscreenScheduleTests {
    static let actor = PackageRuntimeFixture.key(0x500)
    static let house = OffscreenPlace(
        location: .interior(FormID(0x900)), worldspace: nil, point: .zero
    )

    @Test func aLowActorUpdatesEvery54GameSeconds() {
        #expect(OffscreenScheduleCore.updateSeconds() == 54)
        #expect(OffscreenScheduleCore.updateSeconds(timescale: 0) == 1080)
        #expect(OffscreenScheduleCore.isDue(now: 100, last: nil, interval: 54))
        #expect(!OffscreenScheduleCore.isDue(now: 150, last: 100, interval: 54))
        #expect(OffscreenScheduleCore.isDue(now: 154, last: 100, interval: 54))
        #expect(OffscreenScheduleCore.isDue(now: 50, last: 100, interval: 54), "clock went back")
    }

    @Test func theReadoutNamesTheStepPackageCellAndHour() {
        let step = OffscreenStep(
            kind: .placed, package: FormID(0x102), place: FakePackageWorld.stall,
            gameSeconds: 86400 * 3 + 37800
        )
        #expect(step.readout.hasPrefix("placed package "))
        #expect(step.readout.contains("RiftenWorld"))
        #expect(step.readout.hasSuffix("at 10.5"))
        let none = OffscreenStep(kind: .stays, package: nil, place: nil, gameSeconds: 0)
        #expect(none.readout == "stays no package at 0.0")
    }

    /// Three real seconds at the default timescale.
    static func update(_ coordinator: PackageCoordinator, _ world: FakePackageWorld) {
        let now = world.packageClock?.totalGameSeconds ?? 0
        world.packageClock = GameClock(totalGameSeconds: now + 60)
        coordinator.advance()
    }

    /// The first update asks for a path, and the next one takes the door at once.
    @Test func anUnloadedActorWalksToItsPackagePlace() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x102])
        world.offscreenActorList = [OffscreenActor(
            key: Self.actor, base: FormID(0x600), place: Self.house
        )]
        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty)
        #expect(world.offscreenPathGoals == [FakePackageWorld.stall])
        #expect(coordinator.offscreen.steps[Self.actor]?.kind == .walks)
        #expect(world.scriptEvents == [.begin])

        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty, "the next update is not due yet")

        Self.update(coordinator, world)
        #expect(world.offscreenMoves.map(\.place) == [FakePackageWorld.stall])
        #expect(coordinator.offscreenReadout(for: Self.actor)?.hasPrefix("stays") == true)
        #expect(world.scriptEvents == [.begin])

        Self.update(coordinator, world)
        #expect(world.offscreenMoves.count == 1)
        #expect(world.scriptEvents == [.begin, .end], "it stood in the place at this update")

        world.offscreenActorList = []
        Self.update(coordinator, world)
        #expect(coordinator.offscreen.registered.isEmpty)
        #expect(coordinator.offscreenReadout(for: Self.actor) == nil)
    }

    @Test func aSitPackageWalksToItsSeatAndNeverSits() throws {
        for package: UInt32 in [0x103, 0x104] {
            let (coordinator, world) = try Self.coordinator(packages: [package])
            var seat = FakePackageWorld.stall
            seat.reference = PackagePlaceReference(
                key: PackageRuntimeFixture.key(0x700), kind: .furniture
            )
            world.offscreenPlaces = [0x700: seat]
            world.offscreenTargets = [
                PackageRuntimeFixture.key(0x700): OffscreenTarget(place: seat)
            ]
            world.offscreenActorList = [OffscreenActor(
                key: Self.actor, base: FormID(0x600), place: Self.house
            )]
            coordinator.advance()
            Self.update(coordinator, world)
            Self.update(coordinator, world)
            #expect(world.offscreenMoves.map(\.place.point) == [FakePackageWorld.place])
            #expect(world.seatings.isEmpty)
            #expect(coordinator.offscreen.runs[Self.actor]?.execution.runner.hasEnded == false)
        }
    }

    @Test func aLoadedActorOrOneWithoutAPlaceIsNotMoved() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x101])
        world.offscreenActorList = [
            OffscreenActor(key: Self.actor, base: FormID(0x600), place: Self.house),
            OffscreenActor(
                key: PackageRuntimeFixture.key(0x501), base: FormID(0x600), place: Self.house
            )
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty)
        #expect(coordinator.offscreen.steps[Self.actor]?.kind == .stays)
        #expect(coordinator.offscreen.steps[Self.actor]?.place == Self.house)
        #expect(coordinator.processReadout["low"] == 1)
        #expect(coordinator.processReadout["middleHigh"] == 0)
        #expect(coordinator.offscreen.registered.keys.sorted() == [Self.actor])
    }

    @Test func aNewGamePutsEveryActorStraightAtItsPackagePlace() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x102])
        let loaded = PackageRuntimeFixture.key(0x501)
        world.offscreenActorList = [
            OffscreenActor(key: Self.actor, base: FormID(0x600), place: Self.house),
            OffscreenActor(key: loaded, base: FormID(0x600), place: Self.house)
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        coordinator.placeActorsAtPackagePlaces()
        #expect(coordinator.placementDue)
        coordinator.advance()
        #expect(!coordinator.placementDue)
        let placed = world.offscreenMoves.prefix(2)
        #expect(placed.map(\.actor) == [Self.actor, loaded])
        #expect(placed.allSatisfy { $0.place == FakePackageWorld.stall })
        #expect(coordinator.offscreen.registered.keys.sorted() == [Self.actor])

        let moves = world.offscreenMoves.count
        coordinator.advance()
        #expect(world.offscreenMoves.count == moves, "the placement runs once")
    }

    @Test func aPlacementLeavesAFightingActorWhereItIs() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x102])
        let loaded = PackageRuntimeFixture.key(0x501)
        world.offscreenActorList = [
            OffscreenActor(key: loaded, base: FormID(0x600), place: Self.house)
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        coordinator.advance()
        world.activity = .fighting
        coordinator.placeActorsAtPackagePlaces()
        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty)
        #expect(!coordinator.placementDue)
    }

    @Test func anActorOfACellThatLoadsStartsAtItsPackagePlace() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x104])
        let loaded = PackageRuntimeFixture.key(0x501)
        world.offscreenArrivals = [
            loaded: OffscreenActor(key: loaded, base: FormID(0x600), place: Self.house)
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        coordinator.advance()
        #expect(world.offscreenMoves.map(\.actor) == [loaded])
        #expect(world.offscreenMoves.map(\.place) == [FakePackageWorld.stall])

        coordinator.advance()
        #expect(world.offscreenMoves.count == 1, "an actor arrives once")

        coordinator.startAnew(loaded)
        coordinator.advance()
        #expect(world.offscreenMoves.count == 2, "a restarted actor is placed again")
        #expect(coordinator.registeredActors[loaded] == FormID(0x600))
        coordinator.advance()
        #expect(world.offscreenMoves.count == 2, "it restarts once")
    }

    @Test func aQuestAliasPackageGoesBeforeTheActorsOwn() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x101])
        world.offscreenActorList = [OffscreenActor(
            key: Self.actor, base: FormID(0x600), place: Self.house
        )]
        world.aliasStacks = [
            Self.actor: [PackageAliasStack(packages: [FormID(0x102)], quest: FormID(0x900))]
        ]
        coordinator.advance()
        #expect(world.offscreenPathGoals == [FakePackageWorld.stall])
        #expect(coordinator.offscreen.steps[Self.actor]?.package == FormID(0x102))
    }

    static func coordinator(
        packages: [UInt32]
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let fallback = try PackageRuntimeFixture.package(id: 0x101, editorID: "Fallback")
        let walk = try PackageRuntimeFixture.package(
            id: 0x102, editorID: "WorkAtStall", procedureNames: ["Travel"],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 0)
            ))]
        )
        let sit = try PackageRuntimeFixture.package(
            id: 0x103, editorID: "SitAtStall", procedureNames: ["Sit"],
            dataInputs: [Package.DataInput(index: 0, type: "SingleRef", value: .target(
                Package.Target(rawKind: 0, value: 0x700, countOrDistance: 0)
            ))]
        )
        let post = try PackageRuntimeFixture.package(
            id: 0x104, editorID: "SitAtPost", procedureNames: ["Sit"],
            dataInputs: [Package.DataInput(index: 0, type: "SingleRef", value: .target(
                Package.Target(rawKind: 3, value: 0x700, countOrDistance: 0)
            ))]
        )
        let lounge = try PackageRuntimeFixture.package(
            id: 0x105, editorID: "Lounge", procedureNames: ["Sandbox"],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 0)
            ))]
        )
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: packages)
        let world = FakePackageWorld()
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [fallback, walk, sit, post, lounge],
                actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }
}

extension OffscreenScheduleTests {
    /// The placement of a new game makes the actor pick again.
    @Test func aPlacementMakesASandboxingActorPickAgain() throws {
        let (coordinator, world) = try Self.coordinator(packages: [0x105])
        let loaded = PackageRuntimeFixture.key(0x501)
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        world.feet = FakePackageWorld.place
        coordinator.advance()
        try coordinator.startStandingMeal(of: loaded)
        let requests = world.sandboxRequests.count
        coordinator.advance()
        #expect(world.sandboxRequests.count == requests)
        #expect(world.endedActivities.isEmpty)

        world.offscreenActorList = [
            OffscreenActor(key: loaded, base: FormID(0x600), place: Self.house)
        ]
        coordinator.placeActorsAtPackagePlaces()
        coordinator.advance()
        #expect(world.offscreenMoves.map(\.actor) == [loaded])
        #expect(world.sandboxRequests.count == requests + 1)
        #expect(world.endedActivities == [.eatStanding])
    }
}
