// KeepAnEyeOn: whom the actor follows once it goes out of sight, and what the sandbox
// beside the procedure does meanwhile. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct KeepAnEyeOnTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let guest = PackageRuntimeFixture.key(0x501)
    private static let other = PackageRuntimeFixture.key(0x502)
    private static let shelf = SIMD3<Float>(400, 0, 0)
    private static let place = PackageWatchArea.place(PackagePlace(point: .zero, radius: 1000))

    private static func machine(area: PackageWatchArea? = place) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .keepAnEyeOn, center: .zero)
        setup.targets = [other, guest]
        setup.observationArea = area
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        return machine
    }

    private static func target(
        _ key: ReferenceKey = guest, sees: Bool = false,
        change: (inout PackageWatchedTarget) -> Void = { _ in }
    ) -> PackageWatchedTarget {
        var target = PackageWatchedTarget(key: key, point: shelf)
        target.sight = PackageSight(wasDetected: true, hasLineOfSight: sees, isInViewCone: sees)
        target.isInArea = true
        change(&target)
        return target
    }

    private static func sense(
        _ machine: inout PackageProcedureMachine, _ targets: [PackageWatchedTarget],
        from actor: SIMD3<Float> = .zero
    ) -> [PackageProcedureCommand] {
        var senses = PackageSenses(actor: actor, watched: nil)
        senses.watchTargets = targets
        return machine.handle(.sensed(senses))
    }

    @Test func itNeedsAnObservationAreaAndWatchesItsTargets() {
        #expect(Self.machine(area: nil).state == .failed)
        #expect(Self.machine().guardSuspects == [Self.other, Self.guest])
    }

    @Test func onlyAKnownActorOutOfSightInsideTheAreaIsFollowed() {
        let refused = [
            Self.target(sees: true), Self.target { $0.isDown = true },
            Self.target { $0.isInArea = false }, Self.target { $0.isInEndArea = true },
            Self.target { $0.sight.wasDetected = false }
        ]
        var machine = Self.machine()
        #expect(Self.sense(&machine, refused).isEmpty)
        #expect(machine.pursued == nil)
        #expect(Self.sense(&machine, refused + [Self.target()])
            == [.pursue(Self.guest), .pace(.sprint), .move(to: Self.shelf)])
    }

    @Test func itStopsInSightAndGoesOnWhenTheTargetHidesAgain() {
        var machine = Self.machine()
        _ = Self.sense(&machine, [Self.target()])
        #expect(Self.sense(&machine, [Self.target()]).isEmpty, "the walk goes on")
        #expect(Self.sense(&machine, [Self.target(sees: true)]) == [.stop])
        #expect(machine.pursued == Self.guest)
        #expect(
            Self.sense(&machine, [Self.target { $0.sight.hasLineOfSight = true }])
                == [.pace(.sprint), .move(to: Self.shelf)],
            "behind its back is out of view"
        )
        #expect(Self.sense(&machine, [Self.target()], from: [260, 0, 0]) == [.stop])
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.state == .waiting)
    }

    /// The target does not have to move, and there is no wait.
    @Test func aFailedPathIsAskedForAgainAtTheNextUpdate() {
        var machine = Self.machine()
        _ = Self.sense(&machine, [Self.target()])
        for _ in 0 ..< 2 {
            #expect(machine.handle(.movementFailed).isEmpty)
            #expect(Self.sense(&machine, [Self.target()]).last == .move(to: Self.shelf))
        }
        #expect(machine.pursued == Self.guest)
        _ = machine.handle(.movementFailed)
        #expect(Self.sense(&machine, [Self.target(sees: true)]).isEmpty, "in view it stands")
    }

    @Test func aFollowerAsksAgainAfterAFailedPath() {
        var setup = PackageProcedureSetup(kind: .follow, center: .zero)
        setup.watched = Self.guest
        setup.far = 200
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        let senses = PackageSenses(actor: .zero, watched: Self.shelf)
        #expect(machine.handle(.sensed(senses)).last == .move(to: Self.shelf))
        #expect(machine.handle(.sensed(senses)).isEmpty, "the walk goes on")
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.sensed(senses)).last == .move(to: Self.shelf))
    }

    @Test func anotherFollowerKeepsItFurtherAway() {
        var machine = Self.machine()
        let crowded = Self.target { $0.spacing = 401 }
        #expect(Self.sense(&machine, [crowded]) == [.pursue(Self.guest)])
        #expect(Self.sense(&machine, [Self.target()]).last == .move(to: Self.shelf))
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.state == .waiting)
    }

    @Test func thePursuitEndsWithTheAreaAndWithTheTarget() {
        let ends: [[PackageWatchedTarget]] = [
            [], [Self.target { $0.isInArea = false }], [Self.target { $0.isInEndArea = true }]
        ]
        for targets in ends {
            var machine = Self.machine()
            _ = Self.sense(&machine, [Self.target()])
            #expect(Self.sense(&machine, targets) == [.stop, .endPursuit(Self.guest)])
            #expect(machine.pursued == nil)
            #expect(machine.state == .waiting)
        }
    }

    // MARK: - In a session

    private let world = FakePackageWorld()

    /// Actors that sandbox and keep an eye on the guest inside cell 0x900, but not near the
    /// package place.
    private func coordinator(actors: [UInt32] = [0x500]) throws -> PackageCoordinator {
        let area = Package.Location(rawKind: 1, value: 0x900, radius: 0)
        let end = Package.Location(rawKind: 0, value: 0x700, radius: 50)
        var package = try PackageRuntimeFixture.package(
            id: 0x120, editorID: "SandboxAndKeepEyeOn",
            dataInputs: [
                Package.DataInput(index: 0, type: "SingleRef", value: .target(
                    Package.Target(rawKind: 0, value: 0x501, countOrDistance: 0)
                )),
                Package.DataInput(index: 1, type: "Location", value: .location(area)),
                Package.DataInput(index: 2, type: "Location", value: .location(end))
            ]
        )
        package.details.branches = try [
            PackageProcedureTreeTests.branch("Simultaneous", children: 2),
            PackageProcedureTreeTests.procedure("Sandbox"),
            PackageProcedureTreeTests.procedure("KeepAnEyeOn", inputs: [0, 1, 2])
        ]
        world.residents = try actors.map {
            try PackageRuntimeFixture.residentActor($0, base: 0x620)
        }
        world.targetReference = Self.guest
        world.referenceKinds[Self.guest] = .actor
        world.positions[Self.guest] = Self.shelf
        world.spaces[Self.guest] = .interior(FormID(0x900))
        return try PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [
                    0x620: PackageRuntimeFixture.actorBase(id: 0x620, packages: [0x120])
                ], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    private func sandbox(of coordinator: PackageCoordinator) -> PackageProcedureMachine? {
        coordinator.executions[Self.actor]?.sandboxMachine
    }

    @Test func theSandboxStopsForThePursuitAndPicksAnewAfterIt() throws {
        let coordinator = try coordinator()
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(coordinator.guardSuspects == [Self.actor: [Self.guest]])
        #expect(coordinator.pursuits.isEmpty, "the actor never saw the guest")
        world.sights[Self.guest] = PackageSight(wasDetected: true)
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits == [PackagePursuit(actor: Self.actor, target: Self.guest)])
        #expect(world.actions == [.lookAt(Self.guest)])
        #expect(world.moves.last == Self.shelf)
        #expect(sandbox(of: coordinator)?.state == .waiting)
        coordinator.advance(by: 0.1)
        #expect(sandbox(of: coordinator)?.state == .waiting)
        // The guest leaves the cell.
        world.spaces[Self.guest] = .interior(FormID(0x901))
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits.isEmpty)
        #expect(world.actions == [.lookAt(Self.guest), .endLook(Self.guest)])
        #expect(sandbox(of: coordinator)?.state != .waiting)
    }

    @Test func aGuestNearTheEndAreaAndAThingAreLeftAlone() throws {
        let coordinator = try coordinator()
        world.sights[Self.guest] = PackageSight(wasDetected: true)
        world.positions[Self.guest] = FakePackageWorld.place
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits.isEmpty)
        world.positions[Self.guest] = Self.shelf
        world.referenceKinds[Self.guest] = .furniture
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits.isEmpty)
    }

    /// The second follower stays behind the first by both bodies and the gap of 192 units.
    @Test func theSecondFollowerStaysBehindTheFirst() throws {
        let coordinator = try coordinator(actors: [0x500, 0x503])
        let second = PackageRuntimeFixture.key(0x503)
        world.sights[Self.guest] = PackageSight(wasDetected: true)
        world.positions[Self.actor] = Self.shelf + SIMD3(0, 100, 0)
        world.positions[second] = Self.shelf + SIMD3(0, 331, 0)
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits.map(\.actor) == [Self.actor, second])
        #expect(!world.moves.contains(Self.shelf), "both stand near enough")
        world.positions[second] = Self.shelf + SIMD3(0, 333, 0)
        coordinator.advance(by: 0.1)
        #expect(world.movers.last == second)
        #expect(world.moves.last == Self.shelf)
        // The package goes, and the pursuit with it.
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(coordinator.pursuits.isEmpty)
    }
}
