// A platform a script moves carries and turns the loose body on it. Synthetic bodies only.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct ScriptedCollisionMoveTests {
    private static let platform = FormID(0x400)
    private static let key = ReferenceKey.generated(1)

    /// A plate of 100 by 100 by 10 units whose top is at height 0.
    private static func plate(isKeyframed: Bool = true) -> StaticCollisionShape {
        let half = SIMD3<Float>(50, 50, 5)
        let centre = SIMD3<Float>(0, 0, -5)
        var shape = StaticCollisionShape(
            reference: platform, transform: MatrixMath.translation(centre),
            geometry: .box(halfExtents: half),
            bounds: ModelBounds(min: centre - half, max: centre + half)
        )
        shape.layer = 2
        shape.isMeshTree = true
        if isKeyframed {
            shape.keyframed = KeyframedBody(
                placement: matrix_identity_float4x4, maximumLinearSpeed: 200,
                maximumAngularSpeed: 10
            )
        }
        return shape
    }

    private static func move(
        _ velocity: SIMD3<Float>, spin: SIMD3<Float> = .zero, to place: SIMD3<Float> = .zero
    ) -> ScriptedCollisionMove {
        ScriptedCollisionMove(
            pose: MatrixMath.translation(place), velocity: velocity, angularVelocity: spin
        )
    }

    /// The body after `steps` on the plate, which `move` places anew before each.
    private static func body(
        after steps: Int, at start: SIMD3<Float>,
        move: (Float) -> ScriptedCollisionMove
    ) throws -> DynamicBody {
        var bodies = [DynamicBody(
            key: key, reference: FormID(0x300), cell: .interior(FormID(0x10)),
            definition: RagdollFixture.bone(center: start).definition,
            originPosition: start, orientation: .identityRotation
        )]
        for step in 1 ... steps {
            let shape = move(Float(step) * PhysicsStep.fixedTimeStep).moved(plate())
            DynamicBodySolver.step(
                bodies: &bodies, world: DynamicStepWorld(staticCandidates: { _ in [shape] }),
                dt: PhysicsStep.fixedTimeStep
            )
        }
        return try #require(bodies.first)
    }

    @Test func aMovedShapeStandsWhereTheMoveIs() {
        let moved = Self.move(SIMD3(0, 0, 40), to: SIMD3(0, 0, 30)).moved(Self.plate())
        #expect(moved.transform.columns.3 == SIMD4(0, 0, 25, 1))
        #expect(moved.bounds.max.z == 30)
        #expect(moved.layer == 2 && moved.isMeshTree)
        #expect(moved.keyframed == nil)
        #expect(moved.motion?.linear == SIMD3(0, 0, 40))
    }

    @Test func aFixedShapeStaysBehind() {
        let moved = Self.move(SIMD3(0, 0, 40), to: SIMD3(0, 0, 30))
            .moved(Self.plate(isKeyframed: false))
        #expect(moved.transform.columns.3.z == -5)
        #expect(moved.motion == nil)
    }

    @Test func aBodyThatIsTooFastOrStillIsOnlyPlaced() {
        #expect(Self.move(SIMD3(201, 0, 0)).moved(Self.plate()).motion == nil)
        #expect(Self.move(.zero, spin: SIMD3(0, 0, 11)).moved(Self.plate()).motion == nil)
        #expect(Self.move(.zero).moved(Self.plate()).motion == nil)
        #expect(Self.move(SIMD3(200, 0, 0)).moved(Self.plate()).motion != nil)
    }

    @Test func aRisingPlateLiftsTheBody() throws {
        let start = SIMD3<Float>(0, 0, 12)
        let rest = try Self.body(after: 120, at: start) { _ in Self.move(.zero) }
        let lifted = try Self.body(after: 120, at: start) { time in
            Self.move(SIMD3(0, 0, 40), to: SIMD3(0, 0, 40 * time))
        }
        #expect(abs(lifted.position.z - rest.position.z - 40) < 4)
    }

    @Test func aTurningPlateMovesTheBodyAround() throws {
        let start = SIMD3<Float>(30, 0, 12)
        let turned = try Self.body(after: 120, at: start) { _ in
            Self.move(.zero, spin: SIMD3(0, 0, 0.5))
        }
        #expect(turned.position.y > 3)
    }

    @Test func aMovingShapeWakesOnlyTheBodiesItMayTouch() {
        var world = DynamicBodyWorld()
        for (id, place) in [(UInt64(1), SIMD3<Float>(0, 0, 8)), (2, SIMD3(500, 0, 8))] {
            world.add(DynamicBodyPlacement(
                key: .generated(id), reference: FormID(0x300),
                definition: RagdollFixture.bone(center: place).definition,
                originPosition: place, orientation: .identityRotation
            ), in: .interior(FormID(0x10)))
        }
        world.sleepExcessBodies(over: 0)
        world.wakeBodies(near: Self.move(.zero).moved(Self.plate()))
        #expect(world.body(for: .generated(1))?.isSleeping == true)
        world.wakeBodies(near: Self.move(SIMD3(0, 0, 10)).moved(Self.plate()))
        #expect(world.body(for: .generated(1))?.isSleeping == false)
        #expect(world.body(for: .generated(2))?.isSleeping == true)
    }
}
