// The path of an actor that flees outside combat.
// Rules: docs/skyrim/combat/fleeing.md#the-run-without-a-door.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationFlightTests {
    private static let field = CellSceneLocation.interior(FormID(1))

    /// A field of 4,000 by 4,000 units, or a strip along x.
    private static func graph(rows: Int = 20) throws -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        try graph.setCell(field, scene: NavigationRuntimeFixture.scene(
            location: field, navmeshes: [NavigationRuntimeFixture.grid(
                id: 0x100, columns: 20, rows: rows, spacing: 200
            )]
        ))
        return graph
    }

    private static func run(
        _ graph: RuntimeNavigationGraph, from start: SIMD3<Float>, foes: [SIMD3<Float>],
        clearance: Float = 1500, door: SIMD3<Float>? = nil
    ) -> NavigationPath? {
        var graph = graph
        var query = NavigationPathQuery(start: start, target: door ?? start, capsuleRadius: 16)
        query.flight = NavigationFlight(
            threats: foes, origin: start, clearance: clearance, headsForDoor: door != nil
        )
        guard case let .path(path) = graph.findPath(query) else { return nil }
        return path
    }

    @Test func aRunEndsFarFromItsStartAndNotTowardsTheFoe() throws {
        let start = SIMD3<Float>(2050, 2050, 0)
        let foe = SIMD3<Float>(2350, 2050, 0)
        let path = try #require(Self.run(Self.graph(), from: start, foes: [foe]))
        let end = try #require(path.waypoints.last)
        #expect(simd_distance(end, start) >= 1500)
        #expect(end.x <= start.x + 200)
        #expect(path.target == end)
    }

    /// In a dead end the only way leads past the foe, and the actor takes it.
    @Test func withoutAnotherWayItRunsPastTheFoe() throws {
        let start = SIMD3<Float>(50, 60, 0)
        let path = try #require(Self.run(
            Self.graph(rows: 1), from: start, foes: [SIMD3(700, 60, 0)]
        ))
        #expect(try #require(path.waypoints.last).x >= 1500)
    }

    @Test func aRunWithNoPlaceFarEnoughHasNoPath() throws {
        let path = try Self.run(
            Self.graph(rows: 1), from: SIMD3(50, 60, 0), foes: [SIMD3(700, 60, 0)],
            clearance: 9000
        )
        #expect(path == nil)
    }

    @Test func aRunToADoorEndsAtTheDoor() throws {
        let door = SIMD3<Float>(3000, 2050, 0)
        let path = try #require(Self.run(
            Self.graph(), from: SIMD3(2050, 2050, 0), foes: [SIMD3(1000, 2050, 0)], door: door
        ))
        #expect(path.waypoints.last == door)
    }

    @Test func aStepCostsItsLengthTheDangerAndTheWayBack() {
        let flight = NavigationFlight(
            threats: [.zero], origin: SIMD3(1000, 0, 0), clearance: 600, headsForDoor: false
        )
        let away = flight.stepCost(from: SIMD3(1000, 0, 0), to: SIMD3(1100, 0, 0))
        #expect(away == 100)
        let back = flight.stepCost(from: SIMD3(1000, 0, 0), to: SIMD3(900, 0, 0))
        #expect(back == 1_000_100)
        // Half the radius from the foe: 256 x 256 x (1 - 1/4).
        let near = flight.stepCost(from: SIMD3(28, 0, 0), to: SIMD3(128, 0, 0))
        #expect(near == 100 + 49152)
        #expect(flight.mayStop(at: SIMD3(1600, 0, 9000)))
        #expect(!flight.mayStop(at: SIMD3(1599, 0, 0)))
        #expect(!flight.mayStop(at: SIMD3(100, 0, 0)))
    }

    @Test func aPackageSetsTheRadiusOfTheDangerCircle() {
        let flight = NavigationFlight(
            threats: [.zero], origin: SIMD3(1000, 0, 0), clearance: 0, headsForDoor: false,
            radius: 100
        )
        #expect(!flight.mayStop(at: SIMD3(99, 0, 0)))
        #expect(flight.mayStop(at: SIMD3(100, 0, 0)))
        #expect(flight.stepCost(from: SIMD3(100, 0, 0), to: SIMD3(200, 0, 0)) == 100)
    }
}
