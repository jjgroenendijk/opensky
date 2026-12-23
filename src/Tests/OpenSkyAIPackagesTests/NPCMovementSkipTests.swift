// The walk of a loaded actor while time passes at once
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMovementSkipTests {
    private typealias Fixture = NPCMovementRuntimeTests
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let street = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
    private static let house = CellSceneLocation.interior(FormID(0x200))

    private static func walk(
        _ waypoints: [SIMD3<Float>], door: NavigationDoorCrossing? = nil
    ) throws -> NPCMovementRuntime {
        let goal = try #require(waypoints.last)
        var runtime = NPCMovementRuntime()
        let started = runtime.start(Fixture.start(
            actor: actor, path: Fixture.path(waypoints: waypoints, target: goal, door: door)
        ))
        #expect(started)
        // The first update finds the cell the walker is in.
        runtime.advance(by: 0.01, world: Fixture.world(cellAt: { _ in street }))
        return runtime
    }

    private static func feet(_ runtime: NPCMovementRuntime) throws -> SIMD3<Float> {
        try #require(runtime.readouts().first).feetPosition
    }

    @Test func aSkipCoversTheSecondsTimesTheSpeed() throws {
        var runtime = try Self.walk([SIMD3(100_000, 0, 0)])
        let start = try Self.feet(runtime).x
        #expect(runtime.skipWalks(seconds: 0) { _ in Self.street }.count == 1)
        #expect(try Self.feet(runtime).x == start)
        _ = runtime.skipWalks(seconds: 10) { _ in Self.street }
        let first = try Self.feet(runtime).x - start
        #expect(first > 0)
        _ = runtime.skipWalks(seconds: 20) { _ in Self.street }
        #expect(try abs(Self.feet(runtime).x - start - 3 * first) < 1)
    }

    /// A walk stops at the end of its path, round every corner, and tells the new cell.
    @Test func aLongSkipEndsOnTheLastPoint() throws {
        let goal = SIMD3<Float>(100, 200, 0)
        var runtime = try Self.walk([SIMD3(100, 0, 0), goal])
        let walk = try #require(
            runtime.skipWalks(seconds: 900) { $0.y > 100 ? Self.house : Self.street }.first
        )
        #expect(walk.actor == Self.actor)
        #expect(walk.doors.isEmpty)
        #expect(walk.handoff?.reason == .cellHandoff)
        #expect(walk.handoff?.cell == Self.house)
        #expect(try simd_distance(Self.feet(runtime), goal) < 0.01)
        let again = runtime.skipWalks(seconds: 900) { _ in Self.house }
        #expect(again.first?.handoff == nil)
        runtime.advance(by: 0.01, world: Fixture.world(cellAt: { _ in Self.house }))
        #expect(runtime.readouts().first?.state == .arrived)
    }

    @Test func aLoadDoorOnTheWayIsUsedAtOnce() throws {
        let door = FormID(0xA00)
        let goal = SIMD3<Float>(5100, 0, 0)
        var runtime = try Self.walk(
            [SIMD3(100, 0, 0), SIMD3(5000, 0, 0), goal],
            door: NavigationDoorCrossing(door: door, waypointIndex: 0)
        )
        let walk = try #require(runtime.skipWalks(seconds: 900) { _ in Self.house }.first)
        #expect(walk.doors == [door])
        #expect(walk.handoff == nil, "the door moves the actor to its cell")
        #expect(try simd_distance(Self.feet(runtime), goal) < 0.01)
    }
}
