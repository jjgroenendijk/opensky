// NPC corridor following, door handoff, bounded recovery,
// sparse persistence, and a crowd.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCMovementRuntimeTests {
    /// Heading pi/2 faces +x, along the paths, so walks start without a turn in place.
    static let facingPlusX = SIMD3<Float>(0, 0, .pi / 2)

    let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)

    @Test
    func followsDoorCorridorAndPersistsSettlePoints() throws {
        let path = Self.path(
            waypoints: [SIMD3(0, 0, 0), SIMD3(40, 0, 0), SIMD3(100, 0, 0), SIMD3(140, 0, 0)],
            target: SIMD3(140, 0, 0),
            door: NavigationDoorCrossing(door: FormID(0xA00), waypointIndex: 1)
        )
        var runtime = NPCMovementRuntime()
        var persistence: [NPCMovementPersistence] = []
        var doors: [FormID] = []
        runtime.onPersist = { persistence.append($0) }
        runtime.onDoorCrossing = { _, door in doors.append(door) }
        let started = runtime.start(Self.start(actor: actor, path: path))
        #expect(started)

        let world = Self.world(
            cellAt: { position in
                position.x < 80
                    ? .exterior(CellCoordinate(x: 0, y: 0))
                    : .interior(FormID(0x200))
            }
        )
        for _ in 0 ..< 30 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: world)
        }

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .arrived)
        #expect(simd_distance(readout.feetPosition, path.target) <= NPCMover
            .waypointTolerance)
        #expect(doors == [FormID(0xA00)])
        #expect(persistence.map(\.reason) == [.cellHandoff, .arrival])
        #expect(persistence.map(\.cell) == [
            .interior(FormID(0x200)), .interior(FormID(0x200))
        ])
    }

    /// A load has written the actor's place already, so the walk of the old world writes none.
    @Test func aReplacedWorldDropsEveryWalkWithoutAWrite() {
        let path = Self.path(
            waypoints: [SIMD3(0, 0, 0), SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
        )
        var persistence: [NPCMovementPersistence] = []
        var drives: [NPCLocomotionDriveUpdate] = []
        var runtime = NPCMovementRuntime()
        runtime.onPersist = { persistence.append($0) }
        let started = runtime.start(Self.start(actor: actor, path: path))
        #expect(started)
        runtime.onDrive = { drives.append($0) }
        runtime.dropAll()
        #expect(drives.count == 1, "the walk clip stops")
        #expect(runtime.activeMoverCount == 0)
        #expect(runtime.readouts().isEmpty)
        #expect(runtime.transform(for: actor) == nil)
        runtime.persistForSave()
        #expect(persistence.isEmpty)
    }

    @Test
    func aStuckWalkFailsAtOnceAndSaveWritesOnce() throws {
        let path = Self.path(
            waypoints: [SIMD3(0, 0, 0), SIMD3(100, 0, 0)],
            target: SIMD3(100, 0, 0)
        )
        var repaths = 0
        var persistence: [NPCMovementPersistence] = []
        var runtime = NPCMovementRuntime()
        runtime.onPersist = { persistence.append($0) }
        let started = runtime.start(Self.start(actor: actor, path: path))
        #expect(started)
        runtime.persistForSave()

        let blockingWorld = Self.world(
            repath: { _ in
                repaths += 1
                return .path(path)
            },
            collisionQuery: { _ in [Self.wall] }
        )
        var seconds: Float = 0
        while seconds < 6, runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: blockingWorld)
            seconds += 0.1
        }
        #expect(seconds < 2.5)

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .gaveUp)
        #expect(readout.repathCount == 0)
        #expect(repaths == 0, "the procedure asks again, not the walker")
        let outcomes = runtime.takePathOutcomes()
        guard case let .failed(failure)? = outcomes.first?.outcome else {
            Issue.record("the walk did not fail: \(outcomes)")
            return
        }
        #expect(outcomes.count == 1)
        #expect(failure.cause == .stuck)
        #expect(failure.goal == path.target)
        #expect(failure.zone?.radius == PlayerCapsule.standard.radius)
        #expect((failure.zone?.start.x ?? 0) > failure.feet.x)
        #expect(runtime.takePathOutcomes().isEmpty)
        #expect(persistence.map(\.reason) == [.save, .giveUp])
    }

    /// A very slow walker held by a wall: its path fails only off the navmesh of its next
    /// point, and no zone goes into the next request.
    @Test(arguments: [true, false])
    func aSmallMoveFailsOnlyOffTheNavmeshOfThePath(isOff: Bool) {
        let goal = SIMD3<Float>(100, 0, 0)
        var runtime = NPCMovementRuntime()
        let started = runtime.start(Self.start(
            actor: actor, path: Self.path(waypoints: [goal], target: goal), at: SIMD3(6, 0, 0)
        ))
        #expect(started)
        var world = Self.world(collisionQuery: { _ in [Self.wall] })
        world.movementSpeeds = { _ in ActorMovementSpeeds(multiplier: 0.02) }
        world.navmeshAt = { FormID(isOff && $0.x < 50 ? 1 : 2) }
        for _ in 0 ..< 100 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: world)
        }
        let outcomes = runtime.takePathOutcomes()
        guard isOff else {
            #expect(outcomes.isEmpty)
            return
        }
        guard case let .failed(failure)? = outcomes.first?.outcome else {
            Issue.record("the walk did not fail: \(outcomes)")
            return
        }
        #expect(failure.cause == .stuck)
        #expect(failure.zone == nil)
    }

    @Test
    func aWalkWithoutLoadedGroundKeepsItsHeight() throws {
        let marker = SIMD3<Float>(100, 0, 300)
        var runtime = NPCMovementRuntime()
        let started = runtime.start(Self.start(actor: actor, path: .straight(to: marker)))
        #expect(started)
        let base = Self.world()
        var unloaded = NPCMovementWorld(
            sampleGround: { _ in nil }, collisionQuery: base.collisionQuery,
            repath: base.repath, cellAt: base.cellAt
        )
        unloaded.hasGround = { _ in false }
        for _ in 0 ..< 100 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: unloaded)
        }

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .arrived)
        #expect(readout.feetPosition.z > marker.z - 50, "the walk did not fall")
    }

    @Test
    func aWholeCrowdWalksAtOnce() {
        var runtime = NPCMovementRuntime()
        let path = Self.path(
            waypoints: [SIMD3(0, 0, 0), SIMD3(100, 0, 0)],
            target: SIMD3(100, 0, 0)
        )
        for index in 0 ..< 40 {
            let key = ReferenceKey.plugin(name: "movement.esm", objectID: UInt32(index + 1))
            let started = runtime.start(Self.start(actor: key, path: path))
            #expect(started)
        }
        #expect(runtime.activeMoverCount == 40)
    }
}

extension NPCMovementRuntimeTests {
    /// A conversation's hold: the walk stops, the actor turns on the spot, and
    /// the draw path is told about the rotation.
    @Test
    func facingStopsTheMoverTurnsInPlaceAndPublishesTheRotation() throws {
        var runtime = NPCMovementRuntime()
        var drives: [NPCLocomotionDriveUpdate] = []
        var persistence: [NPCMovementPersistence] = []
        runtime.onDrive = { drives.append($0) }
        runtime.onPersist = { persistence.append($0) }
        let walking = runtime.start(Self.start(
            actor: actor,
            path: Self.path(waypoints: [SIMD3(200, 0, 0)], target: SIMD3(200, 0, 0))
        ))
        #expect(walking)
        runtime.advance(by: 0.1, world: Self.world())
        #expect(runtime.activeMoverCount == 1)

        runtime.face(Self.face(actor: actor, target: SIMD3(0, 200, 0)))
        #expect(runtime.activeMoverCount == 0)
        #expect(runtime.activeFacingCount == 1)
        #expect(persistence.map(\.reason).contains(.halt))
        let standing = try #require(runtime.transform(for: actor)).position

        for _ in 0 ..< 60 {
            runtime.advance(by: 1 / 60, world: Self.world())
        }
        let hold = try #require(runtime.facing(for: actor))
        #expect(hold.isSettled)
        #expect(abs(hold.yaw - hold.targetYaw) < 0.01)
        #expect(hold.targetYaw > 0)
        #expect(runtime.transform(for: actor)?.position == standing)
        #expect(runtime.readouts().count == 1)
        #expect(runtime.readouts().first?.state == .facing)
        #expect(runtime.instanceDeltas()[UInt32(1)] != nil)
        #expect(drives.suffix(10).allSatisfy { $0.intent == .still })

        let released = runtime.releaseFacing(actor)
        #expect(released)
        #expect(runtime.activeFacingCount == 0)
        #expect(persistence.last?.reason == .turn)
        // Released where it stands, still pointing where it turned to.
        #expect(runtime.transform(for: actor)?.position == standing)
        #expect(abs((runtime.readouts().first?.yaw ?? 0) - hold.targetYaw) < 0.01)
    }

    /// Rotate in place run of 2 radians a second: a fighter turns at 2.5, and speeds up at
    /// 2 / 0.5 s. At a dialogue it speeds up at twice the run rate.
    @Test
    func aFighterTurnsAtTheCombatRateOfItsMovementType() throws {
        var speeds = ActorMovementSpeeds(speeds: MovementType.Speeds(
            values: [0, 0, 0, 0, 80, 370, 0, 0, 1, 2, 1]
        ))
        func turned(_ speeds: ActorMovementSpeeds, steps: Int) throws -> Float {
            var runtime = NPCMovementRuntime()
            runtime.face(Self.face(actor: actor, target: SIMD3(-200, 1, 0)))
            var world = Self.world()
            world.movementSpeeds = { _ in speeds }
            let start = try #require(runtime.facing(for: actor)).yaw
            for _ in 0 ..< steps {
                runtime.advance(by: 0.1, world: world)
            }
            return try #require(runtime.facing(for: actor)).yaw - start
        }
        let calm = try turned(speeds, steps: 1)
        #expect(abs(calm - 0.02) < 0.001, "half of 4 rad/s2 times 0.1 s squared")
        speeds.isFighting = true
        #expect(try abs(turned(speeds, steps: 1) - 0.25) < 0.001)
        speeds.ramp = MovementRamp(
            accelerationTime: 1, decelerationTime: 1, angularAccelerationTime: 0.5
        )
        #expect(try abs(turned(speeds, steps: 1) - 0.04) < 0.001, "4 rad/s2 for 0.1 s")
    }

    /// A walk requested during a hold takes the yaw back, so the two owners of
    /// a facing cannot both be live.
    @Test
    func walkingAgainEndsTheFacingHold() {
        var runtime = NPCMovementRuntime()
        runtime.face(Self.face(actor: actor, target: SIMD3(0, 200, 0)))
        #expect(runtime.activeFacingCount == 1)
        let started = runtime.start(Self.start(
            actor: actor,
            path: Self.path(waypoints: [SIMD3(200, 0, 0)], target: SIMD3(200, 0, 0))
        ))
        #expect(started)
        #expect(runtime.activeFacingCount == 0)
        #expect(runtime.facing(for: actor) == nil)
        #expect(runtime.activeMoverCount == 1)
    }

    static func face(actor: ReferenceKey, target: SIMD3<Float>) -> NPCFaceStart {
        NPCFaceStart(
            actor: actor,
            formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: facingPlusX),
            scale: 1,
            target: target
        )
    }

    static func start(
        actor: ReferenceKey, path: NavigationPath, at position: SIMD3<Float> = .zero,
        configuration: PlayerMovementConfiguration = .synthetic
    ) -> NPCMoveStart {
        NPCMoveStart(
            actor: actor,
            formID: FormID(1),
            placement: PlacedReference.Placement(position: position, rotation: facingPlusX),
            scale: 1,
            capsule: .standard,
            configuration: configuration,
            path: path
        )
    }

    static func path(
        waypoints: [SIMD3<Float>],
        target: SIMD3<Float>,
        door: NavigationDoorCrossing? = nil
    ) -> NavigationPath {
        NavigationPath(
            waypoints: waypoints,
            doorCrossings: door.map { [$0] } ?? [],
            stats: NavigationPathStats(nodesExpanded: 1, corridorTriangleCount: 1),
            corridor: [],
            cellSequences: [:],
            target: target
        )
    }

    static func world(
        cellAt: @escaping (SIMD3<Float>) -> CellSceneLocation? = { _ in
            .exterior(CellCoordinate(x: 0, y: 0))
        },
        repath: @escaping (NavigationPathQuery) -> NavigationPathResult = { _ in
            .miss(.disconnected)
        },
        collisionQuery: @escaping WalkController.CollisionQuery = { _ in [] }
    ) -> NPCMovementWorld {
        NPCMovementWorld(
            sampleGround: { _ in
                TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1))
            },
            collisionQuery: collisionQuery,
            repath: repath,
            cellAt: cellAt
        )
    }

    /// A free floor: every search finds the straight way.
    static func straightPath(_ query: NavigationPathQuery) -> NavigationPathResult {
        .path(path(waypoints: [query.target], target: query.target))
    }

    static let wall = StaticCollisionShape(
        reference: FormID(0x900),
        transform: MatrixMath.translation(SIMD3(30, 0, 64)),
        geometry: .box(halfExtents: SIMD3(4, 200, 128)),
        bounds: ModelBounds(
            min: SIMD3(26, -200, -64),
            max: SIMD3(34, 200, 192)
        )
    )
}
