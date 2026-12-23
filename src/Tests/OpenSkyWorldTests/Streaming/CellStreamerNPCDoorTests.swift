// The doors a loaded walker finds in the world: which ones count, and when they are used.
// Rules: docs/skyrim/ai/navigation.md#doors-on-the-path.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CellStreamerNPCDoorTests {
    private static let actor = CellStreamerNPCMovementTests.actor
    private static let door = FormID(0x40)

    @MainActor
    private final class Log {
        var uses: [FormID] = []
        var phase: Int32 = 3
    }

    /// A closed door across the walker's way, 60 units ahead of it.
    private static func streamer(_ log: Log, leadsElsewhere: Bool = false) throws -> CellStreamer {
        let centre = SIMD3<Float>(90, 30, 60)
        let half = SIMD3<Float>(3, 60, 60)
        let leaf = StaticCollisionShape(
            reference: door, transform: MatrixMath.translation(centre),
            geometry: .box(halfExtents: half),
            bounds: ModelBounds(min: centre - half, max: centre + half)
        )
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker(
            shapes: [leaf],
            doors: leadsElsewhere ? [CellStreamerFixture.door(
                reference: door.rawValue, destination: 0x41, position: centre
            )] : [],
            interactions: [door: CellStreamerFixture.interaction(
                reference: door.rawValue, position: centre
            )]
        )
        streamer.events.doorOpenState = { _ in log.phase }
        streamer.actors.npcUseDoor = { user, used in
            #expect(user == actor)
            log.uses.append(used)
            log.phase = 2
        }
        #expect(streamer.actors.npcUseDoor != nil)
        #expect(streamer.actors.moveActor(actor, to: SIMD3(150, 30, 0)) == .started)
        return streamer
    }

    private static func walk(_ streamer: CellStreamer, seconds: Float) throws -> Float {
        for _ in 0 ..< Int(seconds * 60) where streamer.actors.isActorWalking(actor) {
            streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        }
        return try #require(streamer.actors.npcMovementReadouts().first?.feetPosition.x)
    }

    @Test func theWalkerUsesTheDoorInItsWayAndWaits() throws {
        let log = Log()
        let streamer = try Self.streamer(log)
        let place = try Self.walk(streamer, seconds: 3)
        #expect(log.uses == [Self.door])
        #expect(place > 40)
        #expect(place < 87)
        #expect(streamer.actors.isActorWalking(Self.actor))
    }

    /// The lock and owner check refuses it.
    @Test func aRefusedDoorIsNotUsed() throws {
        let log = Log()
        let streamer = try Self.streamer(log)
        streamer.actors.npcDoorRules = { _, doors, _ in
            var rules = NavigationDoorRules()
            rules.refused = Set(doors)
            return rules
        }
        _ = try Self.walk(streamer, seconds: 2)
        #expect(log.uses.isEmpty)
    }

    @Test func aDoorThatLeadsElsewhereIsNeverUsed() throws {
        let log = Log()
        let streamer = try Self.streamer(log, leadsElsewhere: true)
        _ = try Self.walk(streamer, seconds: 2)
        #expect(log.uses.isEmpty)
    }

    /// A path's ground ray stops at a wall and at the floor, not at what a ray passes.
    @Test func theGroundRayOfAPathStopsAtShapes() throws {
        let streamer = try Self.streamer(Log())
        let collision = streamer.collision
        let wall = try #require(
            collision.pathGroundHit(from: SIMD3(30, 30, 32), to: SIMD3(150, 30, 32))
        )
        #expect(abs(wall.x - 87) < 0.1)
        let floor = try #require(
            collision.pathGroundHit(from: SIMD3(30, 30, 32), to: SIMD3(30, 30, -256))
        )
        #expect(abs(floor.z) < 0.1)
        #expect(collision.pathGroundHit(from: SIMD3(30, 30, 32), to: SIMD3(60, 30, 32)) == nil)
        #expect(collision.pathGroundHit(from: .one, to: .one) == nil)
    }
}
