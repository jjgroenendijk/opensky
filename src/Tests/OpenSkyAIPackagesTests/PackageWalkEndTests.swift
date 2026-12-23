// How each procedure's walk ends: the goal radius it asks for, and whether it ends with a
// facing. Rules: docs/skyrim/ai/velocity-obstacles.md#the-goal-circle and
// docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageWalkEndTests {
    private static let target = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x950)

    private static func machine(
        _ kind: PackageProcedureKind, configure: (inout PackageProcedureSetup) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(
            kind: kind, center: .zero, destination: SIMD3(100, 0, 0), radius: 50
        )
        configure(&setup)
        return PackageProcedureMachine(setup: setup)
    }

    @Test func aFollowAWanderAndAnIdleMarkerAlwaysAskForAFacing() {
        #expect(Self.machine(.follow).asksFacing)
        #expect(Self.machine(.wander).asksFacing)
        #expect(Self.machine(.useIdleMarker).asksFacing)
        #expect(!Self.machine(.sit).asksFacing)
        #expect(!Self.machine(.sandbox).asksFacing)
    }

    @Test(arguments: [PackageProcedureKind.travel, .flee])
    func aTravelAsksAtAMarkerWithAHeading(kind: PackageProcedureKind) {
        #expect(!Self.machine(kind).asksFacing)
        func near(heading: Float?) -> Bool {
            Self.machine(kind) {
                $0.placeReference = PackagePlaceReference(
                    key: Self.target, kind: .marker, endHeading: heading
                )
            }.asksFacing
        }
        #expect(near(heading: 1))
        #expect(!near(heading: nil))
    }

    @Test func aPatrolTakesRadiusAndFacingFromEachMarker() {
        let points = [SIMD3<Float>(100, 0, 0), SIMD3(200, 0, 0), SIMD3(300, 0, 0)]
        var machine = Self.machine(.patrol) {
            $0.path = Array(points.dropFirst())
            $0.patrolMarkers = [
                PatrolMarker(point: points[0], radius: 200, asksFacing: false),
                PatrolMarker(point: points[1], radius: 0, asksFacing: true)
            ]
        }
        machine.lastGoal = points[0]
        #expect(machine.goalRadius == .units(200))
        #expect(!machine.asksFacing)
        machine.lastGoal = points[1]
        #expect(machine.goalRadius == .units(0), "the actor's default")
        #expect(machine.asksFacing)
        machine.lastGoal = points[2]
        #expect(machine.goalRadius == nil)
        #expect(!machine.asksFacing)
    }

    @Test func anActivateAsksAtAnActorASeatAndAnIdleMarker() {
        func asks(_ target: PackageActivateTarget?, sits: Bool = false) -> Bool {
            Self.machine(.activate) {
                $0.targets = [Self.target]
                $0.activateTargets = [target]
                $0.sitsInTarget = sits
            }.asksFacing
        }
        #expect(!asks(PackageActivateTarget()))
        #expect(!asks(nil))
        #expect(asks(PackageActivateTarget(isActor: true)))
        #expect(asks(PackageActivateTarget(hasEndHeading: true)))
        #expect(asks(PackageActivateTarget(), sits: true))
    }

    /// The coordinator hands both to the world, and names a follower of the player.
    @Test func aFollowersWalkAsksForItsFacing() throws {
        var package = try PackageRuntimeFixture.package(
            id: 0x120, editorID: "FollowPlayer", procedureNames: ["Follow"],
            dataInputs: [Package.DataInput(index: 0, type: "PTDA", value: .target(
                Package.Target(rawKind: 0, value: 0x14, countOrDistance: 0)
            ))]
        )
        package.details.branches = [PackageDetails.Branch(
            type: "Procedure", procedureType: "Follow", dataInputIndexes: [0]
        )]
        let world = FakePackageWorld()
        world.targetReference = .player
        world.positions = [.player: SIMD3(1000, 0, 0)]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        let base = try PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x120])
        let coordinator = PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x610: base], leveledActors: [:])
            ), conditionFunctions: .standard
        ))
        coordinator.advance(by: 1)
        coordinator.advance(by: 1)
        #expect(coordinator.followsPlayer(PackageRuntimeFixture.key(0x500)))
        #expect(!coordinator.followsPlayer(PackageRuntimeFixture.key(0x501)))
        #expect(world.facingRequests.last == true)
    }
}
