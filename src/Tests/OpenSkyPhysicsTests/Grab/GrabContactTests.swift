// What touches a held body, and whether it carries the player.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct GrabContactTests {
    private static func world(
        layer: UInt8 = DynamicBodyDefinition
            .clutterLayer
    ) -> DynamicBodyWorld {
        var world = DynamicBodyWorld()
        world.setCell(
            .interior(FormID(0x10)),
            placements: [Float(8), 20, 40].enumerated()
                .map { index, mass in
                    DynamicBodyPlacement(
                        key: .generated(UInt64(index + 1)),
                        reference: FormID(UInt32(0x200 + index)),
                        definition: DynamicBodyDefinition(
                            volumes: [.radial(first: .zero, second: .zero, radius: 10)], mass: mass,
                            collisionLayer: layer
                        ),
                        originPosition: SIMD3(Float(index) * 100, 0, 10),
                        orientation: .identityRotation
                    )
                }
        )
        return world
    }

    @Test func theHeaviestTouchingBodyCountsAndAFixedShapeDoesNot() throws {
        let world = Self.world()
        var held = try #require(world.body(for: .generated(1)))
        #expect(world.heaviestMass(touching: held) == nil)
        held.touches = [DynamicBodyTouch(struck: .shape(FormID(0x999)), speed: 0)]
        #expect(world.heaviestMass(touching: held) == nil)
        held.touches += [
            DynamicBodyTouch(struck: .body(.generated(2)), speed: 0),
            // A ragdoll meets a loose body as a placed shape.
            DynamicBodyTouch(struck: .shape(FormID(0x202)), speed: 0)
        ]
        #expect(world.heaviestMass(touching: held) == 40)
    }

    @Test func onlyABlockingBodyUnderTheFeetCarries() {
        let capsule = PlayerCapsule.standard
        let onTop = SIMD3<Float>(0, 0, 20.2)
        let trap = Self.world(layer: 14)
        #expect(trap.carries(capsule: capsule, feetPosition: onTop, on: .generated(1)))
        #expect(!trap.carries(capsule: capsule, feetPosition: onTop, on: .generated(2)))
        #expect(!trap.carries(capsule: capsule, feetPosition: onTop, on: .generated(9)))
        #expect(!trap.carries(
            capsule: capsule, feetPosition: SIMD3(-capsule.radius - 9, 0, 0), on: .generated(1)
        ), "the body stands beside the player")
        #expect(!Self.world().carries(
            capsule: capsule, feetPosition: onTop, on: .generated(1)
        ), "the player sinks through light clutter")
    }
}
