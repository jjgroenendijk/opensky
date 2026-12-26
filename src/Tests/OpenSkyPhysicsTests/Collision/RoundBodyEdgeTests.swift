// A round body past the rim of a surface is held by the rim, not by the surface's plane.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct RoundBodyEdgeTests {
    private static let level = simd_quatf(angle: 0, axis: SIMD3(0, 0, 1))

    /// The size, weight, and material of a human head.
    private static func ball(at centre: SIMD3<Float>) -> DynamicBody {
        DynamicBody(
            key: .generated(1), reference: FormID(0x100), cell: .interior(FormID(0x10)),
            definition: DynamicBodyDefinition(
                volumes: [.radial(
                    first: SIMD3(-0.4, 0, 0), second: SIMD3(0.4, 0, 0), radius: 8.587
                )],
                mass: 4, friction: 0.8, restitution: 0.8, damping: (0.1, 0.25)
            ),
            originPosition: centre, orientation: level
        )
    }

    private static func settled(
        _ body: DynamicBody, on shapes: [StaticCollisionShape], steps: Int = 360
    ) -> DynamicBody {
        var bodies = [body]
        DynamicBodyScene.run(
            bodies: &bodies,
            world: DynamicStepWorld(staticCandidates: DynamicBodyScene.query(shapes)),
            steps: steps
        )
        return bodies[0]
    }

    /// The front board of an open crate, 20 high, before a block that stands 5 higher. The
    /// ball's centre is past the board.
    @Test(arguments: [-4, -5.4, -8] as [Float])
    func aBallPastTheRimOfACrateRollsIn(start: Float) {
        let shapes = [
            DynamicBodyScene.floor(z: -20),
            DynamicBodyScene.box(center: SIMD3(0, -1.35, -10), half: SIMD3(20, 1.35, 10)),
            DynamicBodyScene.box(
                center: SIMD3(0, 10.1, -7.5), half: SIMD3(20, 10, 12.6), reference: FormID(3)
            )
        ]
        let ball = Self.settled(Self.ball(at: SIMD3(0, start, 16)), on: shapes)
        #expect(ball.position.z < -9)
        #expect(ball.position.y < -10)
    }

    /// Two floors that share a seam hold a rolling ball as one floor does.
    @Test func aSeamBetweenTwoShapesDoesNotTurnARollingBall() {
        let halves = [
            DynamicBodyScene.quad(
                SIMD3(-200, -200, 0), SIMD3(0, -200, 0), SIMD3(0, 200, 0), SIMD3(-200, 200, 0)
            ),
            DynamicBodyScene.quad(
                SIMD3(0, -200, 0), SIMD3(200, -200, 0), SIMD3(200, 200, 0), SIMD3(0, 200, 0),
                reference: FormID(2)
            )
        ]
        var ball = Self.ball(at: SIMD3(-20, 0, 9.6))
        ball.linearVelocity = SIMD3(60, 0, 0)
        let split = Self.settled(ball, on: halves, steps: 100)
        let whole = Self.settled(ball, on: [DynamicBodyScene.floor()], steps: 100)
        #expect(whole.position.x > 5)
        #expect(simd_distance(split.position, whole.position) < 0.01)
    }

    @Test func aPointPastAHullsEdgeIsPushedAwayFromTheEdge() throws {
        let box = try #require(DynamicCollisionVolume.box(halfExtents: SIMD3(10, 10, 10)))
        let hit = try #require(box.penetration(of: SIMD3(13, 0, 14), radius: 6))
        #expect(simd_distance(hit.normal, SIMD3(0.6, 0, 0.8)) < 1e-3)
        #expect(abs(hit.depth - 1) < 1e-3)
        #expect(box.penetration(of: SIMD3(13, 0, 14), radius: 4.9) == nil)
        let corner = try #require(box.penetration(of: SIMD3(11, 12, 12), radius: 4))
        #expect(simd_distance(corner.normal, SIMD3(1, 2, 2) / 3) < 1e-3)
        let above = try #require(box.penetration(of: SIMD3(3, 0, 12), radius: 6))
        #expect(above == DynamicPenetration(normal: SIMD3(0, 0, 1), depth: 4))
        let inside = try #require(box.penetration(of: SIMD3(9, 0, 0), radius: 0))
        #expect(inside == DynamicPenetration(normal: SIMD3(1, 0, 0), depth: 1))
    }

    /// At a sharp rim the sample is behind one face and in front of the other. The one in
    /// front decides, whatever the order.
    @Test(arguments: [[0, 1, 2, 3, 4, 5], [3, 4, 5, 0, 1, 2]])
    func aSharpRimPushesOutward(order: [UInt32]) throws {
        // A wedge with its rim along x at the origin: both faces fall away from it, and
        // the underside is steeper.
        let vertices: [SIMD3<Float>] = [
            SIMD3(-50, 0, 0), SIMD3(50, 0, 0), SIMD3(0, 50, -20),
            SIMD3(50, 0, 0), SIMD3(-50, 0, 0), SIMD3(0, 50, -40)
        ]
        let shape = StaticCollisionShape(
            reference: FormID(1), transform: matrix_identity_float4x4,
            geometry: .triangleSoup(vertices: vertices, indices: order),
            bounds: ModelBounds(min: SIMD3(-50, 0, -40), max: SIMD3(50, 50, 0))
        )
        let hit = try #require(DynamicBodyContacts.penetration(
            of: SIMD3(0, -3, 4), radius: 6, shape: shape
        ))
        #expect(simd_distance(hit.normal, SIMD3(0, -0.6, 0.8)) < 1e-3)
        #expect(abs(hit.depth - 1) < 1e-2)
    }
}
