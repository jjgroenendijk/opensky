// A top-heavy body on a small base stands still: the vanilla glazed goblet is a
// wide cup on a narrow foot, and it once tipped over on the shelf it stood on.

import Foundation
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicBodyRestingTests {
    /// The goblet's collider as the cell build gives it: a foot 3 by 3.4 units under
    /// a cup 6.2 units wide, around a centre of mass a little off the axis.
    private static func goblet(at foot: SIMD3<Float>) throws -> DynamicBody {
        let offset = SIMD3<Float>(0.088, 0, 0)
        let footBox = try #require(DynamicCollisionVolume.box(
            halfExtents: SIMD3(1.5, 1.7, 2.3), center: SIMD3(0, 0, -3.7) + offset
        ))
        let cup = try #require(DynamicCollisionVolume.box(
            halfExtents: SIMD3(3.1, 3.1, 1.9), center: SIMD3(0, 0, 3.7) + offset
        ))
        return DynamicBody(
            key: .generated(1), reference: FormID(0x100), cell: .interior(FormID(0x10)),
            definition: DynamicBodyDefinition(volumes: [footBox, cup], mass: 0.5),
            originPosition: foot + SIMD3(0, 0, 6.0),
            orientation: .identityRotation
        )
    }

    @Test
    func aGobletStandsOnItsFoot() throws {
        let world = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        var bodies = try [Self.goblet(at: SIMD3(0, 0, 0.3))]
        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 600)
        let body = bodies[0]
        let up = body.orientation.act(SIMD3(0, 0, 1))
        #expect(up.z > 0.999, "the goblet tipped to \(up)")
        #expect(abs(body.position.z - 6) < 1.5, "the goblet ended at \(body.position)")
        #expect(body.isSleeping, "the goblet never came to rest")
    }

    /// Friction holds a body on a gentle slope, and the push that clears overlap must not
    /// carry it down either: that push moves a body whose speed is zero.
    @Test
    func aCubeOnASlopeDoesNotCreepDown() {
        let angle = Float.pi / 18
        let rise = 400 * tan(angle)
        let slope = DynamicBodyScene.quad(
            SIMD3(-400, -400, rise), SIMD3(400, -400, -rise),
            SIMD3(400, 400, -rise), SIMD3(-400, 400, rise)
        )
        let world = DynamicStepWorld(staticCandidates: DynamicBodyScene.query([slope]))
        let turn = simd_quatf(angle: angle, axis: SIMD3(0, 1, 0))
        var bodies = [Self.restless(DynamicBodyScene.cube(
            key: .generated(1), center: turn.act(SIMD3(0, 0, 10)), orientation: turn
        ))]
        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 120)
        let settled = bodies[0].position
        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 600)
        let moved = simd_distance(bodies[0].position, settled)
        #expect(moved < 0.1, "the cube crept \(moved) units in 5 s")
    }

    /// The same body, kept from resting, so that a slow creep shows.
    private static func restless(_ body: DynamicBody) -> DynamicBody {
        var definition = body.definition
        definition.mayRest = false
        return DynamicBody(
            key: body.key, reference: body.reference, cell: body.placingCell,
            definition: definition, originPosition: body.position, orientation: body.orientation
        )
    }
}
