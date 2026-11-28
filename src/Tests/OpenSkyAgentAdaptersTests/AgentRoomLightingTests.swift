// The `state frame` room readout: the camera's lighting room and the colour it shows.

@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkyRenderCore
import simd
import Testing

@MainActor
struct AgentRoomLightingTests {
    @Test func theRoomReadoutShowsTheRoomAndItsColour() throws {
        let room = try #require(OrientedBox(
            transform: matrix_identity_float4x4, halfExtents: SIMD3(repeating: 100)
        ))
        let lit = RenderLighting(
            ambientColor: SIMD3(0.5, 0, 0), directionalAmbient: .black,
            directionalDirection: SIMD3(0, 0, -1), directionalColor: .zero, fog: nil
        )
        let graph = RoomPortalGraph(
            rooms: [room], portals: [], links: [],
            lights: [RoomLight(mainRoom: 0, lighting: lit)]
        )
        var blend = RoomLightingBlend()
        blend.advance(graph: graph, point: .zero, seconds: 0)
        guard case let .object(fields) = AgentRenderStateReads.roomState(blend, cell: lit) else {
            Issue.record("no room object")
            return
        }
        #expect(fields["current"] == AgentJSON(0))
        #expect(fields["from"] == AgentJSON(0))
        #expect(fields["blend"] == AgentJSON(Float(1)))
        #expect(fields["ambient"] == AgentJSON(SIMD3<Float>(0.5, 0, 0)))
        guard case let .object(empty) = AgentRenderStateReads.roomState(
            RoomLightingBlend(), cell: nil
        ) else { return }
        #expect(empty["current"] == .null)
        #expect(empty["ambient"] == .null)
    }
}
