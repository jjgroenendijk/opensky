// The procedure tree of the package an actor's own schedule picks: it runs, stops on a
// new pick, waits during fights and conversations, and queues for mover slots.
// Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageScheduleTreeTests {
    private static let guardKey = PackageRuntimeFixture.key(0x500)
    private static let otherKey = PackageRuntimeFixture.key(0x501)
    private static let scene = PackageOverride(
        packages: [FormID(0x102)],
        owner: PackageOverrideOwner(source: FormID(0x4000), slot: 0), aliasQuest: nil
    )

    @Test func aSchedulePackageWalksAndStopsWhenThePickChanges() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        #expect(world.moves == [FakePackageWorld.place])
        #expect(coordinator.executions[Self.guardKey]?.fromSchedule == true)

        world.packageClock = GameClock(hour: 13)
        coordinator.advance(by: 0.1)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Linger")
        #expect(world.scriptEvents == [.begin, .change, .begin])
        #expect(world.stops == [Self.guardKey])
    }

    /// The blocked wait is 0.02 game hours, 72 game seconds, and the step goes on after it.
    @Test func aTravelAsksAgainAfterTheBlockedWait() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        coordinator.movementSettled(actor: Self.guardKey, reason: .giveUp)
        coordinator.advance(by: 0.1)
        let start = GameClock(hour: 9).totalGameSeconds
        world.packageClock = GameClock(totalGameSeconds: start + 60)
        coordinator.advance(by: 3)
        #expect(world.moves.count == 1)
        world.packageClock = GameClock(totalGameSeconds: start + 80)
        coordinator.advance(by: 1)
        #expect(world.moves.count == 2)
        #expect(world.scriptEvents == [.begin], "the package did not start again")
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "GoToWork")
    }

    /// The actor stands in its area, so its idle time runs out first.
    @Test func aWanderThatGaveUpWalksToANewPoint() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x615)
        world.feet = FakePackageWorld.place
        world.placeRadius = 500
        coordinator.advance()
        coordinator.movementSettled(actor: Self.guardKey, reason: .giveUp)
        coordinator.advance(by: 0.5)
        #expect(world.moves.count == 1)
        coordinator.advance(by: 0.6)
        #expect(world.moves.count == 2)
        #expect(world.moves.first != world.moves.last)
    }

    @Test func treesStartedInOneAdvanceShareOneConditionContext() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x614)
        // Each tree checks a branch condition when it starts.
        world.residents = try [
            PackageRuntimeFixture.residentActor(0x500, base: 0x614),
            PackageRuntimeFixture.residentActor(0x501, base: 0x614)
        ]
        coordinator.advance()
        #expect(world.contextReads == 1, "a context walks the world, so a frame builds one")
    }

    @Test func aScenePackageWinsAndTheScheduleTreeResumes() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        #expect(coordinator.runOverride(Self.scene, actor: Self.guardKey) == .running)
        #expect(coordinator.executions[Self.guardKey]?.fromSchedule == false)

        coordinator.clearOverride(owner: Self.scene.owner, actor: Self.guardKey)
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.guardKey]?.fromSchedule == true)
        #expect(world.scriptEvents == [.begin, .change, .begin, .change, .begin])
        #expect(world.moves.count == 3)
    }

    /// A scene package action none of whose packages can run is done at once, so its
    /// phase does not wait forever.
    @Test func aScenePackageThatCannotRunIsDoneAtOnce() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        let missing = PackageOverride(
            packages: [FormID(0x999)],
            owner: PackageOverrideOwner(source: FormID(0x4000), slot: 1), aliasQuest: nil
        )
        #expect(coordinator.runOverride(missing, actor: Self.guardKey) == .done)
        #expect(coordinator.runOverride(Self.scene, actor: Self.guardKey) == .running)
        #expect(world.moves.count == 2)
    }

    @Test func aFightOrAConversationPausesTheScheduleTree() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.guardKey] == nil)
        #expect(world.stops.isEmpty, "the fight moves the actor now")

        world.activity = .free
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == 2)

        coordinator.suspend(Self.guardKey)
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.guardKey] == nil)
        #expect(world.stops == [Self.guardKey])
        coordinator.resume(Self.guardKey)
        #expect(coordinator.executions[Self.guardKey] != nil)
        #expect(world.scriptEvents == [.begin, .change, .begin, .change, .begin])
    }

    @Test func aMustCompletePackageWithADurationIsLetGoWhenItsTimeIsOver() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x611)
        coordinator.advance()
        world.packageClock = GameClock(hour: 11)
        coordinator.evaluate(Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "MustWork")

        world.packageClock = GameClock(hour: 13)
        coordinator.evaluate(Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Linger")
    }

    /// A quest alias package with "Must Complete" holds the actor like an own one.
    @Test func aMustCompleteAliasPackageHoldsTheActor() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        world.aliasStacks = [
            Self.guardKey: [PackageAliasStack(packages: [FormID(0x112)], quest: FormID(0x900))]
        ]
        coordinator.advance()
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "MustWork")
        #expect(coordinator.runtime?.completing(for: Self.guardKey) == FormID(0x112))
    }

    @Test func aOncePerDayPackageIsNotPickedAgainThatDay() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x612)
        coordinator.advance()
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Daily")
        coordinator.movementSettled(actor: Self.guardKey, reason: .arrival)
        coordinator.advance(by: 0.1)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Linger")

        world.packageClock = GameClock(hour: 20)
        coordinator.evaluate(Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Linger")

        // The day changes at midnight, not 24 hours after the run.
        world.packageClock = GameClock(
            totalGameSeconds: GameClock(hour: 1).totalGameSeconds + GameClock.secondsPerDay
        )
        coordinator.evaluate(Self.guardKey)
        #expect(coordinator.readout(for: Self.guardKey)?.editorID == "Daily")
    }

    /// Of the walks that wait, a scene walk goes first.
    @Test func waitingWalksQueueWithSceneWalksFirst() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        world.residents = try [0x500, 0x501].map {
            try PackageRuntimeFixture.residentActor($0, base: 0x610)
        }
        world.refusesMoves = true
        coordinator.advance()
        #expect(coordinator.movement.waiting.count == 2)

        #expect(coordinator.runOverride(Self.scene, actor: Self.otherKey) == .running)
        world.refusesMoves = false
        let refused = world.movers.count
        coordinator.advance(by: 0.1)
        #expect(world.movers.dropFirst(refused) == [Self.otherKey, Self.guardKey])
        #expect(coordinator.movement.waiting.isEmpty)
    }

    @Test func aSandboxAtAnIdleMarkerLeavesTheWalkToTheIdleRuntime() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x613)
        world.holdsIdleMarker = true
        coordinator.advance()
        coordinator.advance(by: 5)
        #expect(world.moves.isEmpty)
        #expect(coordinator.executions[Self.guardKey]?.machine?.kind == .sandbox)
        #expect(coordinator.allowsSandboxConversation(Self.guardKey), "input 3 is on by default")
        #expect(!coordinator.allowsSandboxConversation(Self.otherKey))
    }

    @Test func restartStartsTheTreeFromItsRoot() throws {
        let (coordinator, world) = try Self.coordinator(base: 0x610)
        coordinator.advance()
        coordinator.restart(Self.guardKey)
        #expect(world.scriptEvents == [.begin, .change, .begin])
        #expect(world.moves.count == 2)
    }

    private static func coordinator(
        base: UInt32
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let place = [Package.DataInput(index: 0, type: "PLDT", value: .location(
            Package.Location(rawKind: 0, value: 0x700, radius: 0)
        ))]
        let work = PackageFixture.scheduleValue(hour: 8, duration: 240)
        let packages = try [
            PackageRuntimeFixture.package(
                id: 0x102, editorID: "WalkThere", procedureNames: ["Travel"], dataInputs: place
            ),
            PackageRuntimeFixture.package(
                id: 0x110, editorID: "GoToWork", schedule: work, procedureNames: ["Travel"],
                dataInputs: place
            ),
            PackageRuntimeFixture.package(id: 0x111, editorID: "Linger", procedureNames: ["Wait"]),
            PackageRuntimeFixture.package(
                id: 0x112, editorID: "MustWork", schedule: work, procedureNames: ["Travel"],
                dataInputs: place, flags: .mustComplete
            ),
            PackageRuntimeFixture.package(
                id: 0x113, editorID: "Daily", procedureNames: ["Travel"], dataInputs: place,
                flags: .oncePerDay
            ),
            PackageRuntimeFixture.package(
                id: 0x114, editorID: "Loiter", procedureNames: ["Sandbox"], dataInputs: place
            ),
            PackageRuntimeFixture.package(
                id: 0x116, editorID: "Stroll", procedureNames: ["Wander"], dataInputs: place
            ),
            checkedWalk(place: place)
        ]
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x110, 0x111]),
            0x611: PackageRuntimeFixture.actorBase(id: 0x611, packages: [0x112, 0x111]),
            0x612: PackageRuntimeFixture.actorBase(id: 0x612, packages: [0x113, 0x111]),
            0x613: PackageRuntimeFixture.actorBase(id: 0x613, packages: [0x114]),
            0x614: PackageRuntimeFixture.actorBase(id: 0x614, packages: [0x115]),
            0x615: PackageRuntimeFixture.actorBase(id: 0x615, packages: [0x116])
        ]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: base)]
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }

    /// A walk whose one branch carries a condition, so starting its tree reads a context.
    private static func checkedWalk(place: [Package.DataInput]) throws -> Package {
        var package = try PackageRuntimeFixture.package(
            id: 0x115, editorID: "CheckedWalk", procedureNames: ["Travel"], dataInputs: place
        )
        var conditions = ConditionList()
        try conditions.decode(field: ConditionEvaluatorFixture.field(functionIndex: 999))
        package.details.branches = [PackageDetails.Branch(
            type: "Procedure", conditionList: conditions, procedureType: "Travel",
            dataInputIndexes: [0]
        )]
        return package
    }
}
