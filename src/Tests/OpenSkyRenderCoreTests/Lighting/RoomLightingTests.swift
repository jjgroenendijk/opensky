// The camera's lighting room and the smoothstep blend between two rooms. Two 200-unit
// rooms side by side along +X; room A lights red 0.2 and room B red 0.6.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import simd
import Testing

struct RoomLightingTests {
    private static func lighting(red: Float, fogNear: Float? = nil) -> RenderLighting {
        RenderLighting(
            ambientColor: SIMD3(red, 0, 0), directionalAmbient: .black,
            directionalDirection: SIMD3(0, 0, -1), directionalColor: .zero,
            fog: fogNear.map {
                FogParameters(
                    nearColor: .zero, farColor: .zero, nearDistance: $0, farDistance: 1000,
                    power: 1, maximum: 1
                )
            }
        )
    }

    private static func box(at center: SIMD3<Float>) throws -> OrientedBox {
        try #require(OrientedBox(
            transform: MatrixMath.translation(center), halfExtents: SIMD3(repeating: 100)
        ))
    }

    /// A at the origin, B east of it, and C, a secondary box of B, east of B.
    private static func graph() throws -> RoomPortalGraph {
        try RoomPortalGraph(
            rooms: [box(at: .zero), box(at: SIMD3(200, 0, 0)), box(at: SIMD3(400, 0, 0))],
            portals: [],
            lights: [
                RoomLight(mainRoom: 0, lighting: lighting(red: 0.2), imageSpace: FormID(0x10)),
                RoomLight(mainRoom: 1, lighting: lighting(red: 0.6)),
                RoomLight(mainRoom: 1)
            ]
        )
    }

    @Test func aRoomKeepsThePointWhileItHoldsIt() throws {
        let graph = try Self.graph()
        // The shared face at x = 100 is in both boxes.
        #expect(graph.lightingRoom(at: SIMD3(100, 0, 0), previous: 1) == 1)
        #expect(graph.lightingRoom(at: SIMD3(100, 0, 0), previous: nil) == 0)
        #expect(graph.lightingRoom(at: SIMD3(400, 0, 0), previous: nil) == 1)
        #expect(graph.lightingRoom(at: SIMD3(400, 0, 0), previous: 1) == 1)
        #expect(graph.lightingRoom(at: SIMD3(0, 500, 0), previous: 0) == nil)
    }

    @Test func aMissingOrBadLightMakesTheRoomItsOwn() throws {
        let graph = try RoomPortalGraph(
            rooms: [Self.box(at: .zero), Self.box(at: SIMD3(200, 0, 0))],
            portals: [], lights: [RoomLight(mainRoom: 7)]
        )
        #expect(graph.lights.map(\.mainRoom) == [0, 1])
    }

    @Test func theNewRoomBlendsInWithASmoothstep() throws {
        let graph = try Self.graph()
        let cell = Self.lighting(red: 0.9)
        var blend = RoomLightingBlend()
        blend.advance(graph: graph, point: .zero, seconds: 0.1)
        #expect(blend.room == 0)
        #expect(blend.lighting(cell: cell)?.ambientColor.x == 0.2)
        blend.advance(graph: graph, point: SIMD3(200, 0, 0), seconds: 0.1)
        #expect(blend.room == 1)
        #expect(blend.fromRoom == 0)
        blend.advance(graph: graph, point: SIMD3(200, 0, 0), seconds: 0.75)
        let red = try #require(blend.lighting(cell: cell)?.ambientColor.x)
        #expect(abs(red - 0.2625) < 1e-5)
        #expect(blend.imageSpaces(cell: FormID(0x20)).map(\.imageSpace) == [
            FormID(0x10), FormID(0x20)
        ])
        // A change mid-blend waits.
        blend.advance(graph: graph, point: .zero, seconds: 0.75)
        #expect(blend.room == 1)
        blend.advance(graph: graph, point: .zero, seconds: 1.5)
        #expect(blend.lighting(cell: cell)?.ambientColor.x == 0.6)
        #expect(blend.imageSpaces(cell: nil) == [ImageSpaceSlot(imageSpace: nil, weight: 1)])
        blend.advance(graph: graph, point: .zero, seconds: 0.1)
        #expect(blend.room == 0)
    }

    @Test func noRoomOrNoCellLightingKeepsTheCellOrExteriorLight() throws {
        var blend = RoomLightingBlend()
        try blend.advance(graph: Self.graph(), point: SIMD3(0, 500, 0), seconds: 0)
        let cell = Self.lighting(red: 0.9)
        #expect(blend.lighting(cell: cell) == cell)
        #expect(blend.lighting(cell: nil) == nil)
        blend.advance(graph: nil, point: .zero, seconds: 0)
        blend.advance(graph: nil, point: .zero, seconds: 1)
        #expect(blend.room == nil)
        blend.duration = 0
        #expect(blend.amount == 1)
    }

    /// A room without its own distances fades from 3500 to 4000 units.
    @Test func theLightFadeBlendsBetweenTwoRooms() {
        var from = Self.lighting(red: 0)
        var to = Self.lighting(red: 0)
        to.lightFade = SIMD2(1500, 2000)
        #expect(from.mixed(with: to, amount: 0.25).lightFade == SIMD2(3000, 3500))
        from.lightFade = SIMD2(500, 1000)
        #expect(from.mixed(with: to, amount: 0.5).lightFade == SIMD2(1000, 1500))
        #expect(from.mixed(with: from, amount: 0.5).lightFade == SIMD2(500, 1000))
    }

    @Test func mixingMovesEveryValueAndSwitchesAOneSidedFog() {
        let from = Self.lighting(red: 0, fogNear: 100)
        let to = Self.lighting(red: 1, fogNear: 300)
        let half = from.mixed(with: to, amount: 0.5)
        #expect(half.ambientColor.x == 0.5)
        #expect(half.fog?.nearDistance == 200)
        #expect(half.directionalDirection == SIMD3(0, 0, -1))
        let noFog = Self.lighting(red: 0)
        #expect(noFog.mixed(with: to, amount: 0.4).fog == nil)
        #expect(noFog.mixed(with: to, amount: 0.6).fog == to.fog)
        let opposite = RenderLighting(
            ambientColor: .zero, directionalAmbient: .black,
            directionalDirection: SIMD3(0, 0, 1), directionalColor: .zero, fog: nil
        )
        #expect(noFog.mixed(with: opposite, amount: 0.5).directionalDirection == SIMD3(0, 0, 1))
    }
}
