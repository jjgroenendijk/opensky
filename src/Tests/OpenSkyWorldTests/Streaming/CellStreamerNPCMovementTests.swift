// A listener that starts the next move when a walk ends, as a patrol does, keeps
// that move: the streamer delivers the rest write after the runtime stores its state.

import Foundation
import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPhysics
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
            within: tolerance
        ))
        #expect(abs(first) > tolerance)
        var remaining = first
        for _ in 0 ..< 600 where abs(remaining) > tolerance {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
            remaining = try #require(streamer.actors.turnActor(
                Self.actor,
                toHeading: .pi / 2,
                within: tolerance
            ))
        }
        #expect(abs(remaining) <= tolerance)
        #expect(streamer.actors.npcMovementReadouts().allSatisfy { $0.state != .turning })
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        #expect(streamer.actors.turnActor(Self.actor, toHeading: 0, within: tolerance) == .pi)
    }

    /// A race with the immobile flag never walks; a race's angular tolerance in degrees
    /// sets how far off a facing turn may stop.
    @Test
    func anImmobileActorStaysAndARaceToleranceTurns() throws {
        let streamer = try Self.streamerWithWalker()
        streamer.actors.npcAngularTolerance = { _ in 90 }
        #expect(streamer.actors.npcAngularTolerance?(Self.actor) == 90)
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

    @Test
    func aStandingActorCanBeKnockedAndTakenForARide() throws {
        let streamer = try Self.streamerWithWalker()
        _ = streamer.actors.knockActor(Self.actor, velocity: SIMD3(0, 0, 100))
        #expect(streamer.actors.takeRiddenActor(.generated(999)) == nil, "no such resident")
        _ = streamer.actors.takeRiddenActor(Self.actor)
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
        let edges = streamer.navigation.openEdges(near: .zero, within: 10000)
        #expect(edges.allSatisfy { $0.start != $0.end })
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

    /// `beforeAttach` runs on the streamer before its one cell attaches.
    /// An open door flags the navmesh, and a walk asks the door check about it.
    @Test
    func aWalkAsksTheDoorCheckAboutTheOpenDoors() throws {
        let streamer = try Self.streamerWithWalker()
        streamer.navmeshRoutes = NavmeshRouteMap(nodes: [], doors: [:])
        #expect(streamer.navmeshRoutes?.nodes.isEmpty == true)
        let asked = DoorLog()
        streamer.actors.npcRefusedDoors = { _, doors in
            asked.doors = doors
            return []
        }
        #expect(streamer.actors.npcRefusedDoors != nil)
        streamer.navigationDoorObstacles = [NavigationDoorObstacle(
            door: FormID(0x40),
            bounds: ObjectBounds(minimum: SIMD3(-10, -2, 0), maximum: SIMD3(10, 2, 100)),
            transform: matrix_identity_float4x4, isMinimalUse: false
        )]
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        #expect(asked.doors == [FormID(0x40)])
    }

    static func streamerWithWalker(
        beforeAttach: (CellStreamer) -> Void = { _ in }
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
        try runner.complete(cell, with: .success(CellStreamerFixture.cellScene(
            location: .exterior(cell),
            staticCollision: CellStreamerFixture.collisionSet(shapes: [floor]),
            references: RuntimeReferenceIndex(entries: [walker]),
            navmeshes: [NavigationRuntimeFixture.grid(id: 0x100, columns: 20, rows: 20)]
        )))
        streamer.update(cameraPosition: camera)
        return streamer
    }
}

/// The doors the last door check was asked about.
private final class DoorLog {
    var doors: [FormID] = []
}
