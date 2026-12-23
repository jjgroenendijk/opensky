// The package shell over a fake session: residency reconcile, the scheduled
// advance, and the suspend and resume latch. Synthetic records only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageCoordinatorTests {
    private static let guardKey = PackageRuntimeFixture.key(0x500)
    private static let otherKey = PackageRuntimeFixture.key(0x501)

    @Test func reconcileDropsDepartedAndAddsArrivedInKeyOrder() {
        let change = PackageCore.reconcile(
            registered: [Self.guardKey: FormID(0x600), Self.otherKey: FormID(0x601)],
            residents: [Self.otherKey: FormID(0x602), Self.guardKey: FormID(0x600)]
        )
        #expect(change.departed.isEmpty)
        #expect(change.arrived == [PackageArrival(actor: Self.otherKey, base: FormID(0x602))])

        let empty = PackageCore.reconcile(
            registered: [Self.guardKey: FormID(0x600)],
            residents: [:]
        )
        #expect(empty.departed == [Self.guardKey])
        #expect(empty.arrived.isEmpty)
    }

    @Test func advanceRegistersResidentsAndDropsLeavers() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [
            PackageRuntimeFixture.residentActor(0x500, base: 0x600),
            PackageRuntimeFixture.residentActor(0x501, base: 0x999)
        ]

        coordinator.advance()

        #expect(coordinator.registeredActors == [Self.guardKey: FormID(0x600)])
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Morning")
        #expect(world.contextReads == 1, "one context serves every actor in one advance")

        world.residents = []
        coordinator.advance(by: 0.5)
        #expect(coordinator.registeredActors.count == 1, "a short absence is a cell handoff")
        for _ in 1 ..< PackageCoordinator.departureGraceFrames {
            coordinator.advance(by: 0.5)
        }
        #expect(coordinator.registeredActors.isEmpty)
        #expect(coordinator.readouts().isEmpty)
    }

    @Test func advanceWaitsForStreamingAndTheClock() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = nil
        coordinator.advance()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        world.packageClock = nil
        coordinator.advance()
        #expect(coordinator.registeredActors.isEmpty)
    }

    @Test func resumeReselectsForTheCurrentTime() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        coordinator.suspend(Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.isSuspended == true)
        #expect(coordinator.isSuspended(Self.guardKey))

        world.packageClock = GameClock(hour: 13)
        coordinator.advance()
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Morning")

        coordinator.resume(Self.guardKey)
        let readout = try #require(coordinator.readout(for: Self.guardKey))
        #expect(readout.isSuspended == false)
        #expect(!coordinator.isSuspended(Self.guardKey))
        #expect(readout.editorID == "Fallback")
    }

    @Test func aPackageStartIsKeptUntilThePackageChanges() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        world.feet = SIMD3(1, 2, 3)
        coordinator.advance()
        world.feet = SIMD3(50, 0, 0)
        coordinator.advance()
        #expect(coordinator.packageStart(of: Self.guardKey) == PackageStart(
            package: FormID(0x100), position: SIMD3(1, 2, 3), space: nil
        ))
        world.packageClock = GameClock(hour: 13)
        coordinator.advance()
        #expect(coordinator.packageStart(of: Self.guardKey)?.position == SIMD3(50, 0, 0))
        #expect(coordinator.packageStart(of: Self.otherKey) == nil)
    }

    /// A scene's travel package runs ahead of the schedule, walks the actor to its
    /// place, and is done on arrival. Clearing it hands the actor back.
    @Test func aScenePackageWalksTheActorAndEndsOnArrival() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(
            packages: [FormID(0x102)], owner: owner, aliasQuest: nil
        )

        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        #expect(world.moves == [FakePackageWorld.place])
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "WalkThere")
        #expect(coordinator.readout(for: Self.guardKey)?.override == owner)

        coordinator.movementSettled(actor: Self.guardKey, reason: .arrival)
        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .done)
        #expect(world.moves.count == 1, "a kept override does not start a second walk")

        coordinator.clearOverride(owner: owner, actor: Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Morning")
        #expect(coordinator.executions.isEmpty)
        // Leaving the package runs its change fragment, after the end of the walk.
        // The schedule's tree changes to the scene's, whose walk ends, then back.
        #expect(world.scriptEvents == [.begin, .change, .begin, .end, .change])
        #expect(coordinator.runOverride(override, actor: Self.otherKey) == .notSimulated)
    }

    /// A walk that finds every mover slot taken waits and asks again each tick.
    @Test func aBusyMoveIsAskedAgainUntilItStarts() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        world.moverSlotsFull = true
        let override = PackageOverride(
            packages: [FormID(0x102)],
            owner: PackageOverrideOwner(source: FormID(0x4000), slot: 0), aliasQuest: nil
        )
        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        coordinator.advance(by: 0.1)
        world.moverSlotsFull = false
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.moves == Array(repeating: FakePackageWorld.place, count: 3))
        #expect(coordinator.executions[Self.guardKey]?.machine?.state == .moving)
        let readout = try #require(coordinator.executions[Self.guardKey]?.readout)
        #expect(readout.state == "moving")
        #expect(readout.pathCount != nil)
        #expect(!readout.running.isEmpty)
    }

    /// A patrol that rides the actor's horse walks the horse, and the horse's arrival
    /// moves the rider's patrol on.
    @Test func aRidingPatrolWalksTheHorse() throws {
        let (coordinator, world) = try Self.coordinator()
        let horse = PackageRuntimeFixture.key(0x900)
        world.horse = horse
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [FormID(0x103)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        #expect(coordinator.mounts[Self.guardKey] == horse)
        coordinator.movementSettled(actor: horse, reason: .arrival)

        // The patrol is static-pathing: one walk through both points, done at the last.
        #expect(world.movers == [horse])
        #expect(world.moves == [FakePackageWorld.patrol[1]])
    }

    /// A flying actor's patrol walks nowhere: each point becomes its flight target in
    /// turn, and the flight's arrival moves it on.
    @Test func aFlyingPatrolSetsFlightTargets() throws {
        let (coordinator, world) = try Self.coordinator()
        world.flies = true
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [FormID(0x103)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        #expect(coordinator.flightTarget(of: Self.guardKey) == .point(FakePackageWorld.patrol[0]))
        coordinator.flightArrived(Self.guardKey)
        #expect(coordinator.flightTarget(of: Self.guardKey) == .point(FakePackageWorld.patrol[1]))
        #expect(world.moves.isEmpty)
    }

    /// A package replaced before it ends runs its change fragment and no end fragment.
    @Test func aReplacedPackageRunsItsChangeFragment() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let walk = PackageOverride(packages: [FormID(0x102)], owner: owner, aliasQuest: nil)
        let ride = PackageOverride(packages: [FormID(0x103)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(walk, actor: Self.guardKey) == .running)
        #expect(coordinator.runOverride(ride, actor: Self.guardKey) == .running)
        #expect(world.scriptEvents == [.begin, .change, .begin, .change, .begin])
    }

    /// After `SetPlayerAIDriven(true)` a scene package walks the player, and the
    /// player's arrival ends it.
    @Test func aScenePackageWalksAnAIDrivenPlayer() throws {
        let (coordinator, world) = try Self.coordinator()
        world.drivesPlayer = true
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 1)
        let override = PackageOverride(packages: [FormID(0x102)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: .player) == .running)
        #expect(world.movers == [.player])
        coordinator.movementSettled(actor: .player, reason: .arrival)
        #expect(coordinator.runOverride(override, actor: .player) == .done)
    }

    /// A tree procedure's act goes to the world, and its success ends the package.
    @Test func aLockDoorsProcedureLocksAndEndsThePackage() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [FormID(0x105)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .done)
        #expect(world.actions == [
            .setDoorsLocked(true, center: FakePackageWorld.place, radius: 0)
        ])
        #expect(world.moves.isEmpty)
    }

    /// A repeating tree whose act the world finishes at once acts once in each update.
    @Test func aRepeatingInstantActWaitsForTheNextUpdate() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [FormID(0x106)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: Self.guardKey) != .notSimulated)
        for count in 1 ... 3 {
            #expect(world.actions.count == count)
            coordinator.advance(by: 0.016)
        }
        #expect(!world.scriptEvents.contains(.end), "its step has no FNAM")
        #expect(coordinator.stepDepth.isEmpty)
    }

    private static func coordinator() throws -> (PackageCoordinator, FakePackageWorld) {
        let morning = try PackageRuntimeFixture.package(
            id: 0x100,
            editorID: "Morning",
            schedule: PackageFixture.scheduleValue(hour: 8, duration: 240)
        )
        let fallback = try PackageRuntimeFixture.package(id: 0x101, editorID: "Fallback")
        let walk = try PackageRuntimeFixture.package(
            id: 0x102, editorID: "WalkThere", procedureNames: ["Travel"],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 0)
            ))]
        )
        var patrol = try PackageRuntimeFixture.package(
            id: 0x104, editorID: "Patrol", procedureNames: ["Patrol"]
        )
        patrol.details.templateInputs = [.init(index: 3, name: "Ride Horse if Possible?")]
        let ride = try PackageRuntimeFixture.package(
            id: 0x103, editorID: "RidePatrol", template: 0x104,
            dataInputs: [Package.DataInput(index: 0, type: "PTDA", value: .target(
                Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
            ))] + [false, false, true, true].enumerated().map { index, flag in
                Package.DataInput(index: Int8(index + 1), type: "CNAM", value: .boolean(flag))
            }
        )
        var lockUp = try PackageRuntimeFixture.package(
            id: 0x105, editorID: "LockUp", procedureNames: ["LockDoors"],
            dataInputs: walk.dataInputs
        )
        lockUp.details.branches = [PackageDetails.Branch(
            type: "Procedure", procedureType: "LockDoors", successCompletesPackage: true,
            dataInputIndexes: [0]
        )]
        var lockAgain = try PackageRuntimeFixture.package(
            id: 0x106, editorID: "LockAgain", procedureNames: ["LockDoors"],
            dataInputs: walk.dataInputs
        )
        lockAgain.details.branches = [
            PackageDetails.Branch(type: "Sequence", branchCount: 1, rootFlags: 1),
            PackageDetails.Branch(
                type: "Procedure", procedureType: "LockDoors", dataInputIndexes: [0]
            )
        ]
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x100, 0x101])
        let player = try PackageRuntimeFixture.actorBase(id: 0x7, packages: [])
        let world = FakePackageWorld()
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [morning, fallback, walk, ride, patrol, lockUp, lockAgain],
                actorTemplates: ActorTemplateResolver(
                    actors: [0x600: actor, 0x7: player], leveledActors: [:]
                )
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }
}

extension PackageCoordinatorTests {
    /// The place of a running Travel follows its reference.
    @Test func aTravelWalksAgainWhenItsReferenceMoves() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        world.placeReference = PackagePlaceReference(key: Self.otherKey, kind: .other)
        world.positions[Self.otherKey] = FakePackageWorld.place
        let override = PackageOverride(
            packages: [FormID(0x102)],
            owner: PackageOverrideOwner(source: FormID(0x4000), slot: 0), aliasQuest: nil
        )
        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        coordinator.advance(by: 0.1)
        #expect(world.moves == [FakePackageWorld.place])
        let far = SIMD3<Float>(900, 0, 0)
        world.positions[Self.otherKey] = far
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.moves == [FakePackageWorld.place, far])
    }
}

extension PackageCoordinatorTests {
    /// A Sky Marker keeps its heading and the patrol's radius; a plain point next to it does not.
    @Test func aFlyingPatrolKnowsItsSkyMarkers() throws {
        let (coordinator, world) = try Self.coordinator()
        let marker = SkyMarker(point: FakePackageWorld.patrol[1], yaw: 2)
        world.flies = true
        world.skyMarkers = [marker]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [FormID(0x103)], owner: owner, aliasQuest: nil)

        #expect(coordinator.runOverride(override, actor: Self.guardKey) == .running)
        #expect(coordinator.flightTarget(of: Self.guardKey) == .point(FakePackageWorld.patrol[0]))
        coordinator.flightArrived(Self.guardKey)
        guard case let .skyMarker(target, _)? = coordinator.flightTarget(of: Self.guardKey) else {
            Issue.record("the second point is no Sky Marker")
            return
        }
        #expect(target == marker)
    }
}

extension PackageCoordinatorTests {
    /// A script's `EvaluatePackage` ends the seconds an actor stands after a conversation, but
    /// not the conversation itself.
    @Test func evaluatePackageReleasesOnlyAnActorThatStands() throws {
        let (coordinator, world) = try Self.coordinator()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        coordinator.suspend(Self.guardKey)
        coordinator.evaluate(Self.guardKey)
        coordinator.endStanding(Self.guardKey)
        #expect(coordinator.isSuspended(Self.guardKey))
        coordinator.stand(Self.guardKey)
        #expect(coordinator.isSuspended(Self.guardKey))
        coordinator.evaluate(Self.guardKey)
        #expect(!coordinator.isSuspended(Self.guardKey))
        coordinator.stand(Self.guardKey)
        coordinator.endStanding(Self.guardKey)
        #expect(!coordinator.isSuspended(Self.guardKey))
    }
}
