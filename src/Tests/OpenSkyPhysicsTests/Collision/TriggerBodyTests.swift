// An actor meets a trigger volume by its own body: a long body by its three capsules, and a
// box with no rotation only by the two grown world boxes. Synthetic volumes only.

@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct TriggerBodyTests {
    /// A horse-like bound: long along the model's forward axis.
    private static let horse = LongBodyShape(halfExtents: SIMD3(30, 100, 70))

    private static func box(
        at center: SIMD3<Float>, halfExtents: SIMD3<Float>, turned: Float = 0
    ) -> TriggerVolume? {
        let transform = MatrixMath.translation(center)
            * float4x4(simd_quatf(angle: turned, axis: SIMD3(0, 0, 1)))
        return TriggerVolume.placed(
            reference: .plugin(name: "trigger.esm", objectID: 1), formID: FormID(1),
            transform: transform, geometry: .box(halfExtents: halfExtents)
        )
    }

    @Test func aLongBodyMeetsABoxItsCentreCapsuleMisses() throws {
        let shape = try #require(Self.horse)
        let box = try #require(Self.box(at: SIMD3(95, 0, 110), halfExtents: SIMD3(repeating: 10)))
        let long = TriggerBody.long(shape, feet: .zero, yaw: 0)
        #expect(long.intersects(box))
        let centre = TriggerBody.upright(shape.pivotCapsule, feet: .zero)
        #expect(!centre.intersects(box))
        let turned = TriggerBody.long(shape, feet: .zero, yaw: .pi / 2)
        #expect(!turned.intersects(box), "a horse facing +Y does not reach a box on +X")
    }

    @Test func aBoxWithNoRotationComparesTheGrownBoxes() throws {
        let capsule = PlayerCapsule.standard
        // The capsule's side is 10 units short of the box's face.
        let face = 100 + capsule.radius + 10
        let body = TriggerBody.upright(capsule, feet: SIMD3(face, 0, 0))
        var plain = try #require(Self.box(at: SIMD3(0, 0, 50), halfExtents: SIMD3(100, 100, 100)))
        #expect(!body.intersects(plain), "the exact test leaves a 10 unit gap")
        plain.isAxisAligned = true
        #expect(body.intersects(plain), "the box test grows the actor's box by 14 units")
        let far = TriggerBody.upright(capsule, feet: SIMD3(face + 10, 0, 0))
        #expect(!far.intersects(plain))
    }

    /// Only the box test looks ahead along the move of one physics step.
    @Test func aPlannedMoveReachesABoxWithNoRotation() throws {
        let capsule = PlayerCapsule.standard
        var box = try #require(Self.box(at: SIMD3(0, 0, 50), halfExtents: SIMD3(1, 100, 100)))
        box.isAxisAligned = true
        // 30 units of gap: 14 of margin, and the rest from a move at 1200 units a second.
        let body = TriggerBody.upright(capsule, feet: SIMD3(1 + capsule.radius + 30, 0, 0))
        #expect(!body.intersects(box))
        let toward = body.planning(SIMD3(-1200, 0, 0))
        #expect(abs(toward.plannedMove.x + 20) < 0.001)
        #expect(toward.intersects(box))
        #expect(!body.planning(SIMD3(1200, 0, 0)).intersects(box))
        box.isAxisAligned = false
        #expect(!toward.intersects(box), "the exact test looks at the place only")
    }

    @Test func aPrimitiveOnTheExactTestHasAMarginOfSevenUnits() throws {
        let capsule = PlayerCapsule.standard
        var box = try #require(Self.box(at: SIMD3(0, 0, 50), halfExtents: SIMD3(100, 100, 100)))
        let near = TriggerBody.upright(capsule, feet: SIMD3(100 + capsule.radius + 5, 0, 0))
        let far = TriggerBody.upright(capsule, feet: SIMD3(100 + capsule.radius + 9, 0, 0))
        #expect(!near.intersects(box))
        box.margin = TriggerVolume.primitiveMargin
        #expect(near.intersects(box))
        #expect(!far.intersects(box))
    }

    @Test func aTurnedBoxUsesTheExactTest() throws {
        let box = try #require(Self.box(
            at: SIMD3(0, 0, 50), halfExtents: SIMD3(100, 20, 100), turned: .pi / 4
        ))
        // Inside the box's world bounds, but beside the thin turned box.
        let beside = TriggerBody.upright(.standard, feet: SIMD3(60, -60, 0))
        #expect(!beside.intersects(box))
        let along = TriggerBody.upright(.standard, feet: SIMD3(50, 50, 0))
        #expect(along.intersects(box))
    }
}
