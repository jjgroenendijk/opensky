// The streamer steps the door trips of its walkers, and moves a walker whose body is gone.

import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerDoorTripTests {
    private static let actor = CellStreamerNPCMovementTests.actor
    private static let door = FormID(0xA00)

    private final class Log {
        var used: [FormID] = []
        var swung: [FormID] = []
        var end: (() -> Void)?
        var isMoving = false
    }

    private func streamer(_ log: Log) throws -> CellStreamer {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        streamer.actors.npcDoorTrips = NPCDoorTripHooks(
            isAutomatic: { _ in false }, act: { _, _ in 60 },
            use: { log.used.append($1) },
            fadeOut: {
                log.end = $1
                return true
            },
            fadeBackIn: { _ in }, leaderRoom: { _, _ in nil }
        )
        #expect(streamer.actors.npcDoorTrips != nil)
        return streamer
    }

    /// A walk to a door at (60, 30) whose far side is at (150, 30).
    private static var start: NPCMoveStart {
        let points: [SIMD3<Float>] = [[60, 30, 0], [150, 30, 0], [170, 30, 0]]
        var start = NPCMoveStart(
            actor: actor, formID: FormID(0x9000),
            placement: PlacedReference.Placement(
                position: SIMD3(30, 30, 0), rotation: SIMD3(0, 0, .pi / 2)
            ),
            scale: 1, capsule: .standard, configuration: .synthetic,
            path: NavigationPath(
                waypoints: points,
                doorCrossings: [NavigationDoorCrossing(door: door, waypointIndex: 0)],
                stats: NavigationPathStats(nodesExpanded: 1, corridorTriangleCount: 1),
                corridor: [], cellSequences: [:], target: points[2]
            )
        )
        start.waitsAtLoadDoors = true
        return start
    }

    @Test func aWalkerPassesAfterTheEventAndTheFade() throws {
        let log = Log()
        let streamer = try streamer(log)
        let started = streamer.actors.npcMovement.start(Self.start)
        #expect(started)
        func advance(_ frames: Int) {
            for _ in 0 ..< frames {
                streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
            }
        }
        func feet() -> Float {
            streamer.actors.npcMovementReadouts().first?.feetPosition.x ?? .nan
        }
        advance(200)
        #expect(log.used.isEmpty)
        streamer.actors.noteActivationDone(Self.actor)
        advance(5)
        #expect(log.used == [Self.door])
        #expect(feet() < 80, "it waits for its fade")
        log.end?()
        advance(1)
        #expect(feet() >= 150)
    }

    /// The conditions of the activate action read live poses, and a body may fade at once.
    @Test func theHooksOfATripReachTheMovementState() throws {
        let streamer = try streamer(Log())
        var poses = 0
        func readPose() {
            poses += streamer.actors.npcTransform(for: Self.actor) == nil ? 0 : 1
        }
        streamer.actors.npcDoorTrips = NPCDoorTripHooks(
            isAutomatic: { _ in
                readPose()
                return false
            },
            act: { actor, _ in
                readPose()
                streamer.actors.noteActivationDone(actor)
                return nil
            },
            use: { _, _ in readPose() },
            fadeOut: { _, end in
                readPose()
                end()
                return false
            },
            fadeBackIn: { _ in readPose() }, leaderRoom: { _, _ in nil }
        )
        let started = streamer.actors.npcMovement.start(Self.start)
        #expect(started)
        for _ in 0 ..< 200 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }
        #expect(poses >= 4)
        #expect(try #require(streamer.actors.npcMovementReadouts().first).feetPosition.x >= 150)
    }

    /// The session caches its actor list by this number.
    @Test func thePoseRevisionRisesOnlyWhenAPoseCanChange() throws {
        let streamer = try streamer(Log())
        var last = streamer.actorPoseRevision
        streamer.actors.noteActivationDone(Self.actor)
        streamer.actors.npcUseDoor = { _, _ in }
        #expect(streamer.actorPoseRevision == last)
        streamer.npcMovementState.carried[Self.actor] = .init(
            position: .zero, rotation: .zero, scale: 1
        )
        #expect(streamer.actorPoseRevision != last)
        last = streamer.actorPoseRevision
        let started = streamer.actors.npcMovement.start(Self.start)
        #expect(started)
        #expect(streamer.actorPoseRevision != last)
    }

    @Test func aLoadDoorSwingsOnceWhileItMoves() throws {
        let log = Log()
        let streamer = try streamer(log)
        streamer.events.onLoadDoorUsed = {
            log.swung.append($0)
            return true
        }
        streamer.events.isLoadDoorMoving = { _ in log.isMoving }
        streamer.actors.swingLoadDoor(Self.door)
        log.isMoving = true
        streamer.actors.swingLoadDoor(Self.door)
        #expect(log.swung == [Self.door])
    }
}
