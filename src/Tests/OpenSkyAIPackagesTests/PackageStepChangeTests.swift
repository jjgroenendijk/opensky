// What a package step does when its place is in another cell, when another step or a fight
// takes over, and when its actor or the session goes. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageStepChangeTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let holder = PackageRuntimeFixture.key(0x701)
    private static let body = SIMD3<Float>(700, 0, 0)

    private let world = FakePackageWorld()

    private func coordinator(
        _ branches: [PackageDetails.Branch], inputs: [Package.DataInput] = [], actors: [UInt32]
            = [0x500]
    ) throws -> PackageCoordinator {
        var package = try PackageRuntimeFixture.package(
            id: 0x130, editorID: "Steps", dataInputs: inputs
        )
        package.details.branches = branches
        world.residents = try actors.map {
            try PackageRuntimeFixture.residentActor($0, base: 0x610)
        }
        return try PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [
                    0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
                ], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    private func travel(
        linked: Bool = false, actors: [UInt32] = [0x500]
    ) throws -> PackageCoordinator {
        try coordinator(
            [PackageProcedureTreeTests.procedure("Travel", inputs: [0], completes: true)],
            inputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: linked ? 6 : 0, value: 0x700, radius: 400)
            ))],
            actors: actors
        )
    }

    /// Two interiors can have the same coordinates.
    @Test func aTravelDoesNotArriveInAnotherCell() throws {
        let coordinator = try travel(linked: true)
        world.linkedPlace = PackagePlace(
            point: FakePackageWorld.place, radius: 400,
            reference: PackagePlaceReference(key: Self.holder, kind: .other)
        )
        world.positions[Self.holder] = FakePackageWorld.place
        world.feet = FakePackageWorld.place
        world.spaces[Self.actor] = .interior(FormID(0x900))
        world.spaces[Self.holder] = .interior(FormID(0x901))
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.isDone == false)
        #expect(world.moves == [FakePackageWorld.place])
        world.spaces[Self.actor] = .interior(FormID(0x901))
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.isDone == true)
        #expect(world.scriptEvents == [.begin, .end])
    }

    /// A session builds the trespass warnings from the running trees when a condition reads them.
    @Test func aStepConditionMayReadTheRunningTrees() throws {
        var guarded = try PackageProcedureTreeTests.procedure("Travel", inputs: [0])
        try guarded.conditionList.decode(
            field: ConditionEvaluatorFixture.field(functionIndex: 143)
        )
        let coordinator = try coordinator(
            [
                PackageProcedureTreeTests.branch("Sequence", children: 2),
                PackageProcedureTreeTests.procedure("Travel", inputs: [0]),
                guarded
            ],
            inputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 400)
            ))]
        )
        var reads = 0
        world.conditionContext.setDeferred { [unowned coordinator] in
            reads += coordinator.trespassWarnings.isEmpty ? 1 : 0
            return PackageConditionResolution(facts: [:])
        }
        coordinator.advance()
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance(by: 0.1)
        #expect(reads > 0)
        #expect(coordinator.executions[Self.actor]?.runner.runningNodes == [2])
    }

    @Test func aPaceEndsWhenAnotherStepWalks() throws {
        let coordinator = try travel()
        coordinator.apply([
            PackageTreeCommand(leaf: 1, command: .pace(.sneak)),
            PackageTreeCommand(leaf: 1, command: .move(to: Self.body)),
            PackageTreeCommand(leaf: 2, command: .move(to: .zero))
        ], actor: Self.actor, endedBefore: false)
        #expect(world.gaits == [.sneak, nil])
        #expect(coordinator.movement.paces.isEmpty)
    }

    /// Two walks start in a frame, and one more in each frame after some were turned away.
    @Test func onlySomePathsAreAskedForInOneFrame() throws {
        let coordinator = try travel(actors: Array(0x500 ..< 0x506))
        coordinator.advance()
        #expect(world.moves.count == 2)
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == 5)
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == 6)
        #expect(coordinator.movement.waiting.isEmpty)
    }

    @Test func aRepeatablePatrolNeverEndsItsPackage() throws {
        let repeatable = Package.DataInput(index: 2, type: "CNAM", value: .boolean(true))
        let start = Package.DataInput(index: 0, type: "PTDA", value: .target(
            Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
        ))
        let patrol = try PackageProcedureTreeTests.procedure(
            "Patrol", inputs: [0, 0xFF, 2], completes: true
        )
        let coordinator = try coordinator([patrol], inputs: [start, repeatable])
        world.feet = [0, 5000, 0]
        coordinator.advance()
        for _ in 0 ..< 6 {
            coordinator.movementSettled(actor: Self.actor, reason: .arrival)
            coordinator.advance(by: 0.1)
        }
        #expect(world.moves.count == 7)
        #expect(world.scriptEvents == [.begin])
        #expect(coordinator.executions[Self.actor]?.isDone == false)
    }

    /// The actor fights again for the same item, and takes it from the body.
    @Test func anAcquireGoesOnWithItsItemAfterAFight() throws {
        let coordinator = try coordinator(
            [PackageProcedureTreeTests.procedure(
                "Acquire", inputs: [0, 0xFF, 0xFF, 0xFF, 1], completes: true
            )],
            inputs: [
                Package.DataInput(index: 0, type: "PTDA", value: .target(
                    Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
                )),
                Package.DataInput(index: 1, type: "CNAM", value: .boolean(true))
            ]
        )
        world.targetReference = Self.holder
        world.positions[Self.holder] = Self.body
        world.finds[Self.holder] = PackageFind(
            reference: Self.holder, item: FormID(0x30), place: .carried
        )
        world.activities[Self.holder] = .fighting
        coordinator.advance()
        #expect(world.actions.last == .attack(Self.holder))
        fight(coordinator)
        #expect(coordinator.executions[Self.actor] == nil)
        let ordered = world.actions.count
        world.activity = .free
        coordinator.advance(by: 0.1)
        #expect(world.actions.count > ordered)
        #expect(world.actions.last == .attack(Self.holder))
        #expect(world.moves.isEmpty)

        fight(coordinator)
        world.activities[Self.holder] = .dead
        world.activity = .free
        coordinator.advance(by: 0.1)
        #expect(world.moves.last == Self.body)
        #expect(world.scriptEvents == [.begin], "the package goes on")

        fight(coordinator)
        #expect(coordinator.resumedSteps(of: Self.actor, package: FormID(0x999)) == nil)
        #expect(world.scriptEvents == [.begin, .change], "another package loses the step")
    }

    private func fight(_ coordinator: PackageCoordinator) {
        world.activity = .fighting
        coordinator.advance(by: 0.1)
    }

    @Test func anActorThatLeavesDropsWhatOnlyALoadedActorHas() throws {
        let coordinator = try travel()
        coordinator.advance()
        let use = PackageWeaponUse(weapon: nil, target: Self.holder)
        coordinator.weaponUses[Self.actor] = use
        coordinator.pursuits = [PackagePursuit(actor: Self.actor, target: Self.holder)]
        coordinator.movement.paces[Self.actor] = PackagePace(gait: .sneak, leaf: 0)
        coordinator.pausedSteps[Self.actor] = coordinator.executions[Self.actor]
        coordinator.endTransientSteps(of: Self.actor)
        #expect(coordinator.weaponUses.isEmpty)
        #expect(world.actions.contains(.endWeaponUse(use)))
        #expect(coordinator.pursuits.isEmpty)
        #expect(coordinator.movement.paces.isEmpty)
        #expect(coordinator.pausedSteps.isEmpty)
    }

    /// Without the new session the actor would only wait for its cell.
    @Test func aReplacedSessionDropsTheOldActorsAtOnce() throws {
        let coordinator = try travel()
        coordinator.advance()
        world.residents = []
        world.awaitingRebuild = [Self.actor]
        coordinator.advance(by: 0.01)
        #expect(coordinator.executions.count == 1)
        coordinator.sessionReplaced()
        coordinator.advance(by: 0.01)
        #expect(coordinator.executions.isEmpty)
        #expect(coordinator.registeredActors.isEmpty)
        #expect(coordinator.instantEntries.awaitsSession)
        world.spaces[.player] = .interior(FormID(0x900))
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x610)]
        coordinator.advance(by: 0.01)
        #expect(!coordinator.instantEntries.awaitsSession)
    }

    /// The walk ends, and the package starts from its first step.
    @Test func aRestartedActorPicksItsPackageAnew() throws {
        let coordinator = try travel()
        coordinator.advance()
        coordinator.pausedSteps[Self.actor] = coordinator.executions[Self.actor]
        coordinator.startAnew(Self.holder)
        coordinator.startAnew(Self.actor)
        #expect(coordinator.restarts == [Self.actor], "only a loaded actor restarts")
        let moves = world.moves.count
        coordinator.advance(by: 0.01)
        #expect(coordinator.restarts.isEmpty)
        #expect(coordinator.pausedSteps.isEmpty)
        #expect(coordinator.executions[Self.actor] != nil)
        #expect(world.moves.count == moves + 1, "it walks again")
    }
}
