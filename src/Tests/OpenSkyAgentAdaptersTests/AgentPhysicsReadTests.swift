// `openskycli game state physics` lists the loose rigid bodies and the awake ones.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct AgentPhysicsReadTests {
    @Test func thePhysicsReadListsTheFastestAwakeBodyFirst() throws {
        let args = AgentArguments(command: "state.physics", values: [:])
        let query = try AgentStateQuery.parse("physics", args)
        #expect(query == .physics)

        var bodies = DynamicBodyWorld()
        bodies.setCell(.interior(FormID(0x10)), placements: [
            Self.placement(object: 1, reference: 0x201),
            Self.placement(object: 2, reference: 0x202)
        ])
        let fast = ReferenceKey.plugin(name: "skyrim.esm", objectID: 2)
        let centre = try #require(bodies.body(for: fast)).position
        bodies.applyImpulse(SIMD3(0, 0, -1000), at: centre, to: fast)
        let host = AgentHost()
        host.fakeStreamer.dynamicBodies = bodies
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        guard
            case let .object(state) = try world.query(query),
            case let .array(awake)? = state["awakeBodies"],
            case let .object(first)? = awake.first
        else {
            Issue.record("the physics read has no list of awake bodies")
            return
        }
        #expect(state["bodies"]?.doubleValue == 2)
        #expect(awake.count == 2)
        #expect(first["ref"] == .formID(0x202))
        #expect(abs((first["speed"]?.doubleValue ?? 0) - 50) < 0.01)
    }

    private static func placement(object: UInt32, reference: UInt32) -> DynamicBodyPlacement {
        let volume = DynamicCollisionVolume.box(halfExtents: SIMD3(repeating: 10))
            ?? .radial(first: .zero, second: .zero, radius: 10)
        return DynamicBodyPlacement(
            key: .plugin(name: "skyrim.esm", objectID: object),
            reference: FormID(reference),
            definition: DynamicBodyDefinition(volumes: [volume], mass: 20),
            originPosition: SIMD3(Float(object) * 40, 0, 0),
            orientation: .identityRotation
        )
    }
}
