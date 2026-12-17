// `state objects` lists each attached reference its parent's node carries this frame.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct AgentAttachedReadoutTests {
    private let host = AgentHost()

    private var world: AgentWorldAdapter {
        AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    @Test func theObjectsReadListsAttachedMoves() throws {
        var delta = simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 0, 1]))
        delta.columns.3 = SIMD4(0, -240, 0, 1)
        host.fakeObjectAnimationWorld.attachedMoves = [
            0x21: AttachedReferenceMove(parent: 0x10, delta: delta)
        ]

        let reply = try world.query(.objects(reference: nil))

        #expect(reply.value(atPath: "attached.0.ref") == .formID(0x21))
        #expect(reply.value(atPath: "attached.0.parent") == .formID(0x10))
        #expect(reply.value(atPath: "attached.0.offset") == AgentJSON(SIMD3<Float>(0, -240, 0)))
        let turn = try #require(reply.value(atPath: "attached.0.rotationDegrees")?.doubleValue)
        #expect(abs(turn - 90) < 1e-3)
    }

    @Test func withoutAMoveNothingIsAttached() throws {
        let reply = try world.query(.objects(reference: nil))
        #expect(reply.value(atPath: "attached") == .array([]))
    }
}
