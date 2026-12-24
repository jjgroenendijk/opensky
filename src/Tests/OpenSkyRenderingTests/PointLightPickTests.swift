// Per-draw point light pick: same choice as a full stable sort, in fixed storage.

@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct PointLightPickTests {
    private static func scene(_ positions: [SIMD3<Float>]) -> RenderScene {
        RenderScene(instances: [], pointLights: positions.map {
            RenderPointLight(position: $0, radius: 100, color: .one, falloffExponent: 1)
        })
    }

    @Test func matchesAStableSortOverManyLights() {
        // A fixed scatter on a small grid, so many lights tie on distance.
        let positions = (0 ..< 200).map { (index: Int) -> SIMD3<Float> in
            let x: Int = index * 7 % 41 - 20
            let y: Int = index * 13 % 37 - 18
            return SIMD3<Float>(Float(x), Float(y), 0)
        }
        let scene = Self.scene(positions)
        let probe = SIMD3<Float>(3, -2, 1)
        let expected = positions.indices.sorted { lhs, rhs in
            let lhsDistance = simd_length_squared(positions[lhs] - probe)
            let rhsDistance = simd_length_squared(positions[rhs] - probe)
            return lhsDistance == rhsDistance ? lhs < rhs : lhsDistance < rhsDistance
        }.prefix(8)
        let pick = scene.nearestPointLightPick(to: probe, limit: 8)
        #expect(pick.count == 8)
        #expect((0 ..< pick.count).map { Int(pick.indices[$0]) } == Array(expected))
    }

    @Test func equalDistancesKeepSceneOrder() {
        let scene = Self.scene(Array(repeating: SIMD3<Float>(1, 0, 0), count: 12))
        let pick = scene.nearestPointLightPick(to: .zero, limit: 8)
        #expect((0 ..< pick.count).map { Int(pick.indices[$0]) } == Array(0 ..< 8))
    }

    @Test func fewLightsKeepAllInSceneOrder() {
        let scene = Self.scene([SIMD3(9, 0, 0), SIMD3(1, 0, 0)])
        let pick = scene.nearestPointLightPick(to: .zero, limit: 8)
        #expect(pick.count == 2)
        #expect(pick.indices[0] == 0)
        #expect(pick.indices[1] == 1)
    }

    @Test func zeroLimitPicksNothing() {
        let scene = Self.scene((0 ..< 10).map { SIMD3(Float($0), 0, 0) })
        #expect(scene.nearestPointLightPick(to: .zero, limit: 0) == PointLightPick())
    }

    @Test func aDrawTakesOnlyLightsThatReachItsSphere() {
        let scene = Self.scene([SIMD3(250, 0, 0), SIMD3(120, 0, 0), SIMD3(60, 0, 0)])
        let pick = scene.reachingPointLightPick(center: .zero, boundRadius: 50, limit: 7)
        // Radius 100: the light at 250 is 200 from the sphere and does not reach.
        #expect((0 ..< pick.count).map { Int(pick.indices[$0]) } == [2, 1])
    }

    /// A moving light far away leaves the places of a draw to the lights that reach it.
    @Test func onlyMovingLightsThatReachTheDrawTakeAPlace() {
        let lights = Self.scene([SIMD3(250, 0, 0), SIMD3(120, 0, 0), SIMD3(60, 0, 0)]).pointLights
        let sphere = SIMD4<Float>(0, 0, 0, 50)
        #expect(lights.reaching(sphere, limit: 7).map(\.position.x) == [120, 60])
        #expect(lights.reaching(sphere, limit: 1).map(\.position.x) == [120])
        #expect(lights.reaching(sphere, limit: -1).isEmpty)
    }

    @Test func theLightsThatCoverMostComeFirst() {
        let lights = [
            RenderPointLight(
                position: SIMD3(300, 0, 0),
                radius: 1000,
                color: .one,
                falloffExponent: 1
            ),
            RenderPointLight(
                position: SIMD3(90, 0, 0),
                radius: 100,
                color: .one,
                falloffExponent: 1
            )
        ]
        let scene = RenderScene(instances: [], pointLights: lights)
        let pick = scene.reachingPointLightPick(center: .zero, boundRadius: 0, limit: 7)
        // 300 / 1000 = 0.3 covers more than 90 / 100 = 0.9.
        #expect((0 ..< pick.count).map { Int(pick.indices[$0]) } == [0, 1])
    }

    @Test func aLightThatSkipsTheLandLeavesTerrainOut() {
        var light = RenderPointLight(position: .zero, radius: 100, color: .one, falloffExponent: 1)
        light.lightsLandscape = false
        let scene = RenderScene(instances: [], pointLights: [light])
        #expect(scene.reachingPointLightPick(center: .zero, boundRadius: 0, limit: 7).count == 1)
        #expect(scene.reachingPointLightPick(
            center: .zero, boundRadius: 0, limit: 7, landscape: true
        ).isEmpty)
    }

    @Test func aPortalStrictLightStaysInRoomsItsPortalsJoin() throws {
        func box(_ x: Float) throws -> OrientedBox {
            var transform = matrix_identity_float4x4
            transform.columns.3 = SIMD4(x, 0, 0, 1)
            return try #require(OrientedBox(transform: transform, halfExtents: SIMD3(50, 50, 50)))
        }
        let portal = try RoomPortalGraph.Portal(box: box(50), rooms: SIMD2(0, 1))
        let rooms = try RoomPortalGraph(
            rooms: [box(0), box(100), box(200)], portals: [portal]
        )
        var light = RenderPointLight(position: .zero, radius: 1000, color: .one, falloffExponent: 1)
        light.portalStrict = true
        let scene = RenderScene(instances: [], pointLights: [light], rooms: rooms)
        func count(room: UInt32) -> Int {
            scene.reachingPointLightPick(center: .zero, boundRadius: 0, limit: 7, room: room).count
        }
        #expect(count(room: 0) == 1)
        #expect(count(room: 1) == 1)
        #expect(count(room: 2) == 0)
    }
}
