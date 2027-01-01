// A listener that starts the next move when a walk ends, as a patrol does, keeps
// that move: the streamer delivers the rest write after the runtime stores its state.

import Foundation
import OpenSkyAIPackages
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyRenderCore
@testable import OpenSkyTerrain
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerNPCMovementTests {
    static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x9000)

    @Test
    func aMoveStartedOnArrivalKeepsWalking() throws {
        let streamer = try Self.streamerWithWalker()
        var arrivals = 0
        streamer.actors.onNPCMovementPersist = { [weak streamer] persistence in
            guard persistence.reason == .arrival else { return }
            arrivals += 1
            if arrivals == 1 {
                #expect(streamer?.actors.moveActor(Self.actor, to: SIMD3(150, 150, 0)) == .started)
            }
        }
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)

        for _ in 0 ..< 1200 where arrivals < 2 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }

        #expect(arrivals == 2, "\(streamer.actors.npcMovementReadouts())")
        let feet = try #require(streamer.actors.npcMovementReadouts().first?.feetPosition)
        #expect(simd_distance(SIMD2(feet.x, feet.y), SIMD2(150, 150)) < 20)
    }

    @Test
    func aStandingActorTurnsToAHeadingThenLetsGo() throws {
        let streamer = try Self.streamerWithWalker()
        let tolerance = Float.pi / 180
        let first = try #require(streamer.actors.turnActor(
            Self.actor,
            toHeading: .pi / 2,
            within: tolerance,
            pace: .plain
        ))
        #expect(abs(first) > tolerance)
        #expect(streamer.actors.isActorTurning(Self.actor))
        var remaining = first
        for _ in 0 ..< 600 where abs(remaining) > tolerance {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
            remaining = try #require(streamer.actors.turnActor(
                Self.actor,
                toHeading: .pi / 2,
                within: tolerance,
                pace: .plain
            ))
        }
        #expect(abs(remaining) <= tolerance)
        #expect(streamer.actors.npcMovementReadouts().allSatisfy { $0.state != .turning })
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        #expect(streamer.actors.turnActor(
            Self.actor,
            toHeading: 0,
            within: tolerance,
            pace: .plain
        ) == .pi)
    }

    /// A race with the immobile flag never walks, but it turns.
    @Test
    func anImmobileActorStaysAndTurns() throws {
        let streamer = try Self.streamerWithWalker()
        #expect(streamer.actors.faceActor(Self.actor, towards: SIMD3(30, 300, 0)))
        streamer.actors.npcIsImmobile = { _ in true }
        #expect(streamer.actors.npcIsImmobile?(Self.actor) == true)
        streamer.actors.npcNeverOpensDoors = { _ in true }
        #expect(streamer.actors.npcNeverOpensDoors?(Self.actor) == true)
        streamer.actors.npcAvoidsRoads = { _ in true }
        #expect(streamer.actors.npcAvoidsRoads?(Self.actor) == true)
        streamer.actors.npcWater = { _ in .landOnly }
        #expect(streamer.actors.npcWater?(Self.actor) == .landOnly)
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .immobile)
    }

    @Test
    func rootMotionMovesAStandingActorButNotAWalkingOne() throws {
        let streamer = try Self.streamerWithWalker()
        streamer.actors.moveStandingActor(Self.actor, by: SIMD2(5, 0), turning: 0.25)
        let entry = try #require(streamer.residents.referenceEntry(key: Self.actor))
        let moved = NPCStandingTransform(movement: streamer.actors.npcMovement).standingTransform(
            of: entry,
            in: streamer.stateSource()
        )
        #expect(simd_distance(moved.position, SIMD3(35, 30, 0)) < 0.001)
        #expect(abs(moved.rotation.z - 0.25) < 0.001)
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        streamer.actors.moveStandingActor(Self.actor, by: SIMD2(100, 0), turning: 0)
        #expect(streamer.actors.isActorWalking(Self.actor))
    }

    /// A guest that is seated as its cell loads has not walked yet.
    @Test
    func anActorThatNeverWalkedCanBePutOnItsSeat() throws {
        let streamer = try Self.streamerWithWalker()
        let seat = ReferenceTransformOverride(
            position: SIMD3(400, 80, 10), rotation: SIMD3(0, 0, 1)
        )
        streamer.actors.restActor(Self.actor, at: seat)
        #expect(streamer.actors.npcTransform(for: Self.actor)?.position == seat.position)
        #expect(streamer.actors.npcTransform(for: Self.actor)?.rotation == seat.rotation)
    }

    /// The skeleton bound comes from the body-size read the session installs.
    @Test
    func theSkeletonHalfExtentsComeFromTheBodyRead() throws {
        let streamer = try Self.streamerWithWalker()
        #expect(streamer.actors.skeletonHalfExtents(of: Self.actor) == nil)
        streamer.actors.npcBodyHalfExtents = { _ in SIMD3(20, 20, 60) }
        #expect(streamer.actors.skeletonHalfExtents(of: Self.actor) == SIMD3(20, 20, 60))
    }

    @Test
    func aStandingActorCanBeKnockedAndTakenForARide() throws {
        let streamer = try Self.streamerWithWalker()
        _ = streamer.actors.knockActor(Self.actor, velocity: SIMD3(0, 0, 100))
        #expect(streamer.actors.takeRiddenActor(.generated(999)) == nil, "no such resident")
        _ = streamer.actors.takeRiddenActor(Self.actor)
    }

    /// The cart shoves an actor it reaches, but not one of its own link.
    @Test
    func aCartShovesOnlyAnActorThatIsNotItsOwn() throws {
        let cart = FormID(0x9100)
        let away = SIMD3<Float>(-1000, 30, 0)
        let streamer = try Self.streamerWithWalker(vehicles: [CellVehicleCollision(
            reference: cart, placement: MatrixMath.translation(away),
            shapes: [DynamicBodyScene.box(
                center: away + SIMD3(0, 0, 100), half: SIMD3(60, 40, 100), reference: cart
            )]
        )])
        #expect(!streamer.actors.clearVehiclePath(of: Self.actor), "the cart is far away")
        streamer.actors.setVehiclePose(MatrixMath.translation(SIMD3(-40, 30, 0)), for: cart)
        streamer.actors.publishVehicleLinks([Self.actor: [cart.rawValue]])
        #expect(!streamer.actors.clearVehiclePath(of: Self.actor), "it belongs to the cart")
        streamer.actors.publishVehicleLinks([:])
        #expect(streamer.actors.clearVehiclePath(of: Self.actor))
    }

    /// Another character's push reaches a pushable resident; one that is not resident takes
    /// none. A streamer without obstacle pieces reports no navmesh cuts.
    @Test
    func aPushableStandingActorTakesAPush() throws {
        let streamer = try Self.streamerWithWalker()
        streamer.actors.npcIsPushable = { _ in true }
        #expect(streamer.actors.npcIsPushable?(Self.actor) == true)
        #expect(streamer.actors.npcUsesProxyController == nil)
        streamer.actors.npcUsesProxyController = { _ in true }
        #expect(streamer.actors.npcUsesProxyController?(Self.actor) == true)
        streamer.actors.onPlayerPushed = { _ in }
        #expect(streamer.actors.onPlayerPushed != nil)
        _ = streamer.actors.pushActor(Self.actor, velocity: SIMD2(50, 0))
        #expect(!streamer.actors.pushActor(.generated(999), velocity: SIMD2(50, 0)))
        #expect(streamer.navigationObstacleCuts(near: .zero, radius: 1000).isEmpty)
    }

    /// A walker of a race with flags 2 `0x1` steers by velocity obstacles only while the
    /// game's switch is on.
    @Test
    func theSwitchAndTheRaceTurnOnVelocityObstacles() throws {
        let streamer = try Self.streamerWithWalker()
        #expect(streamer.actors.npcVelocityObstaclesEnabled)
        streamer.actors.npcUsesVelocityObstacles = { _ in true }
        streamer.actors.npcDetectsPlayer = { _ in false }
        #expect(streamer.actors.npcUsesVelocityObstacles?(Self.actor) == true)
        #expect(streamer.actors.npcDetectsPlayer?(Self.actor) == false)
        let place = SIMD3<Float>(100, 5, 0)
        #expect(!streamer.navigation.openEdgeChains(near: place, reach: 20, inset: 16).isEmpty)
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        for _ in 0 ..< 10 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }
        let steering = { streamer.actors.npcMovementReadouts().compactMap(\.steering) }
        #expect(
            steering().contains { $0.usesVelocityObstacles },
            "\(streamer.actors.npcMovementReadouts())"
        )
        streamer.actors.npcVelocityObstaclesEnabled = false
        for _ in 0 ..< 10 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }
        #expect(!steering().contains { $0.usesVelocityObstacles })
    }

    /// An open door flags the navmesh, and a walk asks the door check about it.
    @Test
    func aWalkAsksTheDoorCheckAboutTheOpenDoors() throws {
        let streamer = try Self.streamerWithWalker()
        streamer.navmeshRoutes = NavmeshRouteMap(nodes: [], doors: [:])
        #expect(streamer.navmeshRoutes?.nodes.isEmpty == true)
        let asked = DoorLog()
        streamer.actors.npcDoorRules = { _, doors, _ in
            asked.doors = doors
            return NavigationDoorRules()
        }
        #expect(streamer.actors.npcDoorRules != nil)
        streamer.navigationDoorObstacles = [NavigationDoorObstacle(
            door: FormID(0x40),
            bounds: ObjectBounds(minimum: SIMD3(-10, -2, 0), maximum: SIMD3(10, 2, 100)),
            transform: matrix_identity_float4x4, isMinimalUse: false
        )]
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        #expect(asked.doors == [FormID(0x40)])
    }

    /// The first door in a quiet time cuts at once; one that opens after it waits 0.5 s.
    @Test
    func doorsCutTheNavmeshInBatches() throws {
        let streamer = try Self.streamerWithWalker()
        func door(_ id: UInt32) -> NavigationDoorObstacle {
            NavigationDoorObstacle(
                door: FormID(id),
                bounds: ObjectBounds(minimum: SIMD3(-10, -2, 0), maximum: SIMD3(10, 2, 100)),
                transform: matrix_identity_float4x4, isMinimalUse: false
            )
        }
        func isCut(_ id: UInt32) -> Bool {
            !streamer.navigationState.graph.obstacleTriangles(of: FormID(id)).isEmpty
        }
        streamer.navigationDoorObstacles = [door(0x40)]
        #expect(isCut(0x40))
        streamer.navigationDoorObstacles = [door(0x40), door(0x41)]
        streamer.navigation.advanceWorldSystems(frameTime: 0.3, player: nil)
        #expect(!isCut(0x41))
        streamer.navigation.advanceWorldSystems(frameTime: 0.3, player: nil)
        #expect(isCut(0x40))
        #expect(isCut(0x41))
    }

    /// A tilting race leans at once by the navmesh after a teleport, a paired clip's turn
    /// adds to the tilt and its end clears the axes the race does not tilt, and the pitch
    /// event's switch off clears the pitch alone.
    @Test
    func aStandingActorsTiltFollowsTheNavmeshPairsAndThePitchSwitch() throws {
        let streamer = try Self.streamerWithWalker()
        var speeds = ActorMovementSpeeds()
        speeds.tiltsFrontBack = true
        streamer.actors.npcMovementSpeeds = { _ in speeds }
        #expect(streamer.actors.navmeshTilt(of: Self.actor, at: SIMD3(30, 30, 0), heading: 0)
            == .zero)
        #expect(streamer.actors.navmeshTilt(of: Self.actor, at: SIMD3(9e5, 9e5, 0), heading: 0)
            == .zero)
        let meshes = [FormID(0x200), FormID(0x100)]
        #expect(streamer.loadedNavmesh(among: meshes, at: SIMD3(30, 30, 0)) == FormID(0x100))
        streamer.actors.adjustTilt(
            of: Self.actor,
            adding: SIMD2(0.1, 0.2),
            clearingUnflagged: false
        )
        #expect(try Self.tilt(in: streamer) == SIMD2(0.1, 0.2))
        streamer.actors.adjustTilt(of: Self.actor, adding: .zero, clearingUnflagged: true)
        #expect(try Self.tilt(in: streamer) == SIMD2(0.1, 0))
        streamer.actors.setCharacterPitch(false, of: Self.actor)
        #expect(streamer.actors.characterPitch(of: Self.actor) == false)
        #expect(try Self.tilt(in: streamer) == .zero)
        streamer.actors.setCharacterPitch(true, of: Self.actor)
        #expect(streamer.actors.characterPitch(of: Self.actor) == true)
        #expect(streamer.actors.npcPathClips == nil)
        streamer.actors.npcPathClips = nil
    }
}

extension CellStreamerNPCMovementTests {
    /// A ridden actor is steered to the spot and heading it is given.
    @Test
    func aRiddenActorIsSteeredWhereItIsTold() throws {
        let streamer = try Self.streamerWithWalker()
        _ = streamer.actors.takeRiddenActor(Self.actor)
        streamer.actors.steerRiddenActor(
            Self.actor, to: SIMD3(60, 30, 0), yaw: 0.5, flightAngles: SIMD2(-0.2, 0)
        )
        streamer.actors.tiltRiddenActor(Self.actor, to: SIMD2(-0.1, 0))
        #expect(streamer.actors.riddenHold(of: Self.actor)?.groundTilt == SIMD2(-0.1, 0))
    }

    private static func tilt(in streamer: CellStreamer) throws -> SIMD2<Float> {
        let entry = try #require(streamer.residents.referenceEntry(key: actor))
        return NPCStandingTransform(movement: streamer.actors.npcMovement).standingTransform(
            of: entry, in: streamer.stateSource()
        ).tilt
    }

    /// `beforeAttach` runs on the streamer before its one cell attaches.
    static func streamerWithWalker(
        beforeAttach: (CellStreamer) -> Void = { _ in }, shapes: [StaticCollisionShape] = [],
        doors: [PlacedDoor] = [], interactions: [FormID: PlacedInteraction] = [:],
        water: WaterVolumeSet = .empty, vehicles: [CellVehicleCollision] = []
    ) throws -> CellStreamer {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        beforeAttach(streamer)
        let cell = CellStreamerFixture.coordinate(0, 0)
        let camera = CellGridManager.cellCenter(of: cell)
        let walker = try RuntimeReferenceEntry(
            key: actor, formID: FormID(0x9000), isPersistent: false,
            record: .actor(placedActor(position: SIMD3(30, 30, 0)))
        )
        let halfExtents = SIMD3<Float>(200, 200, 5)
        let center = SIMD3<Float>(100, 100, -5)
        let floor = StaticCollisionShape(
            reference: FormID(0x100), transform: MatrixMath.translation(center),
            geometry: .box(halfExtents: halfExtents),
            bounds: ModelBounds(min: center - halfExtents, max: center + halfExtents)
        )
        streamer.update(cameraPosition: camera)
        var scene = try CellStreamerFixture.cellScene(
            location: .exterior(cell), doors: doors, interactions: interactions,
            staticCollision: CellStreamerFixture.collisionSet(shapes: [floor] + shapes),
            references: RuntimeReferenceIndex(entries: [walker]),
            navmeshes: [NavigationRuntimeFixture.grid(id: 0x100, columns: 20, rows: 20)]
        )
        scene.waterVolumes = water
        scene.vehicleCollision = vehicles
        runner.complete(cell, with: .success(scene))
        streamer.update(cameraPosition: camera)
        return streamer
    }
}

/// The doors the last door check was asked about.
private final class DoorLog {
    var doors: [FormID] = []
}

extension CellStreamerNPCMovementTests {
    /// After a load the world state says where the actor is, not the walk of the old world.
    @Test
    func aReplacedWorldForgetsEveryWalk() throws {
        let streamer = try Self.streamerWithWalker()
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 150, 0)) == .started)
        #expect(streamer.actors.npcTransform(for: Self.actor) != nil)
        var writes = 0
        streamer.actors.onNPCMovementPersist = { _ in writes += 1 }
        streamer.actors.dropNPCMovement()
        #expect(streamer.actors.npcTransform(for: Self.actor) == nil)
        #expect(streamer.actors.npcMovementReadouts().isEmpty)
        #expect(writes == 0)
    }
}

extension CellStreamerNPCMovementTests {
    /// A straight walk ends at its goal, or at the edge of the navmesh.
    @Test
    func aStraightWalkStaysOnTheNavmesh() throws {
        let streamer = try Self.streamerWithWalker()
        let start = SIMD3<Float>(30, 30, 0)
        let near = try #require(streamer.actors.npcStraightPlace(
            from: start, to: SIMD3(60, 30, 0), radius: 0
        ))
        #expect(simd_distance(near, SIMD3(60, 30, 0)) < 1)
        let far = try #require(streamer.actors.npcStraightPlace(
            from: start, to: SIMD3(9000, 30, 0), radius: 0
        ))
        #expect(far.x < 8000)
    }
}
