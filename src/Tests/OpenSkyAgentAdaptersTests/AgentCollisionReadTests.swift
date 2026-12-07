// `openskycli game state collision` lists the static shapes near a point.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct AgentCollisionReadTests {
    @Test func theCollisionReadListsTheNearestShapeFirst() throws {
        let args = AgentArguments(
            command: "state.collision", values: ["pos": "10,0,0", "radius": "64"]
        )
        let query = try AgentStateQuery.parse("collision", args)
        #expect(query == .collision(position: SIMD3(10, 0, 0), radius: 64))

        let host = AgentHost()
        let collision = FakeCellStreamerCollisionPort()
        collision.collisionCandidatesResult = [
            Self.box(reference: 0x63880, centre: SIMD3(200, 0, 0)),
            Self.box(reference: 0x1234, centre: SIMD3(40, 0, 0))
        ]
        host.fakeStreamer.collision = collision
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        guard
            case let .object(state) = try world.query(query),
            case let .array(shapes)? = state["shapes"],
            case let .object(first)? = shapes.first
        else {
            Issue.record("the collision read is not a list of shapes")
            return
        }
        #expect(shapes.count == 2)
        #expect(first["ref"] == .formID(0x1234))
        #expect(first["kind"] == "box")
        #expect(first["distance"]?.doubleValue == 20)
    }

    private static func box(reference: UInt32, centre: SIMD3<Float>) -> StaticCollisionShape {
        let half = SIMD3<Float>(repeating: 10)
        return StaticCollisionShape(
            reference: FormID(reference),
            transform: matrix_identity_float4x4,
            geometry: .box(halfExtents: half),
            bounds: ModelBounds(min: centre - half, max: centre + half)
        )
    }
}
