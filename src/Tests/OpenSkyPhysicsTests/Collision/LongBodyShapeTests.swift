// A horse's skeleton bound gives two end capsules and a body capsule along its back; a
// human's gives none. The ends stop the nose and tail, and the body stops the back.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct LongBodyShapeTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)

    @Test
    func aHorseHasTwoEnds() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        #expect(shape.isForwardLong)
        #expect(abs(shape.endRadius - 52.7) < 0.01)
        #expect(abs(shape.endOffset - (103.29 - 31.82 - 8)) < 0.01)
        #expect(abs(shape.bodyRadius - 31.82) < 0.01)
        #expect(abs(shape.bodyHeight - (84.52 - 31.82 + 84.52)) < 0.01)
        #expect(abs(shape.bodyHalfLength - (103.29 - 31.82)) < 0.01)
    }

    @Test
    func anUprightBodyHasNone() {
        #expect(LongBodyShape(halfExtents: SIMD3(22, 14, 64)) == nil)
        #expect(LongBodyShape(halfExtents: SIMD3(30, 40, 35)) == nil)
    }

    @Test
    func theEndsFollowTheYaw() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let ends = shape.endFeet(at: .zero, yaw: .pi / 2, lift: 32)
        let body = shape.bodyBallFeet(at: .zero, yaw: .pi / 2)
        #expect(abs((body.last?.y ?? 0) - shape.bodyHalfLength) < 0.001)
        #expect(abs(ends[0].y - shape.endOffset) < 0.001 && abs(ends[0].x) < 0.001)
        #expect(abs(ends[1].y + shape.endOffset) < 0.001 && ends[1].z == 32)
    }

    /// The three parts turn as one shape, and a rule that asks for one size gets the whole
    /// body's.
    @Test
    func theCapsulesTurnTogether() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let parts = shape.capsules(axes: BodyAxes(yaw: .pi / 2))
        #expect(parts.count == 3)
        let front = SIMD3(0, shape.endOffset, shape.endRadius)
        #expect(simd_distance((parts[0].first + parts[0].second) / 2, front) < 0.001)
        #expect(simd_distance(parts[0].second - parts[0].first, SIMD3(0, 0, 2)) < 0.001)
        let tip = SIMD3(0, shape.bodyHalfLength, shape.bodyHeight)
        #expect(simd_distance(parts[2].first, tip) < 0.001)
        #expect(shape.measures.radius == shape.bodyRadius)
        #expect(abs(shape.measures.height - 2 * 84.52) < 0.01)
    }

    /// The step probe starts at the tip nearer the contact, a body radius up. The tips turn and
    /// tilt with the body.
    @Test
    func theStepProbeStartsAtTheNearerTip() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let probe = shape.probe(axes: BodyAxes(yaw: 0))
        #expect(probe.radius == shape.bodyRadius && probe.levelHeight == shape.bodyRadius)
        #expect(simd_distance(
            probe.tip(nearest: SIMD3(120, 20, 50)), SIMD3(103.29, 0, 31.82)
        ) < 0.01)
        #expect(simd_distance(
            probe.tip(nearest: SIMD3(-60, 0, 50)), SIMD3(-103.29, 0, 31.82)
        ) < 0.01)
        let up = BodyAxes(forward: SIMD3(0, 0, 1), right: SIMD3(0, -1, 0))
        #expect(simd_distance(
            shape.probe(axes: up).tip(nearest: SIMD3(0, 0, 90)), SIMD3(-31.82, 0, 103.29)
        ) < 0.01)
        #expect(StepProbeOrigin(tips: [], levelHeight: 0, radius: 1).tip(nearest: .one) == .zero)
    }

    /// A contact on the side of the end capsule lies behind the tip, so the probe goes sideways
    /// from the tip and meets the rock there.
    @Test(arguments: [(50, true), (130, false)] as [(Float, Bool)])
    func aRockBesideTheEndIsProbedFromTheTip(height: Float, isStep: Bool) throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let rock = DynamicBodyScene.box(
            center: SIMD3(80, 72, height / 2), half: SIMD3(100, 20, height / 2)
        )
        let contacts = move(shape, by: SIMD3(0, 2, 0), against: rock).contacts
        #expect(!contacts.isEmpty)
        #expect(!CapsuleCollisionContact.steps(among: contacts).isEmpty == isStep)
    }

    private func move(
        _ shape: LongBodyShape, by displacement: SIMD3<Float>, axes: BodyAxes = BodyAxes(yaw: 0),
        against obstacle: StaticCollisionShape
    ) -> CapsuleMoveResult {
        let rule = CapsuleStepRule(probeHeight: shape.stepProbeHeight, reach: shape.stepReach)
        return CapsuleWorldCollider(longBody: shape, axes: axes, stepRule: rule).move(
            from: .zero, displacement: displacement, query: DynamicBodyScene.query([obstacle])
        )
    }

    /// The box face is 100 units ahead, and the nose sphere reaches 116.2 units.
    @Test
    func aBoxAheadStopsTheNose() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let box = DynamicBodyScene.box(center: SIMD3(150, 0, 80), half: SIMD3(50, 50, 80))
        let result = move(shape, by: SIMD3(10, 0, 0), against: box)
        #expect(abs(result.position.x + 16.2) < 0.1, "position \(result.position)")
        let behind = DynamicBodyScene.box(center: SIMD3(350, 0, 80), half: SIMD3(50, 50, 80))
        #expect(move(shape, by: SIMD3(10, 0, 0), against: behind).position == SIMD3(10, 0, 0))
    }

    /// A beam at 110 to 120 units stops the back; the end spheres pass under it.
    @Test
    func aLowBeamStopsTheBack() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let beam = DynamicBodyScene.box(center: SIMD3(110, 0, 115), half: SIMD3(5, 200, 5))
        let blocked = move(shape, by: SIMD3(10, 0, 0), against: beam).position
        #expect(blocked.x < 8, "position \(blocked)")
        let high = DynamicBodyScene.box(center: SIMD3(110, 0, 300), half: SIMD3(5, 200, 5))
        #expect(move(shape, by: SIMD3(10, 0, 0), against: high).position == SIMD3(10, 0, 0))
    }

    /// A body tilted like the slope has both ends on it, so nothing pushes it back.
    @Test
    func aTiltedBodyWalksUpItsSlope() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let angle: Float = 15 * .pi / 180
        let normal = SIMD3<Float>(-sinf(angle), 0, cosf(angle))
        var transform = simd_float4x4(simd_quatf(angle: -angle, axis: SIMD3(0, 1, 0)))
        transform.columns.3 = SIMD4(-11 * normal, 1)
        let ramp = StaticCollisionShape(
            reference: FormID(3), transform: transform,
            geometry: .box(halfExtents: SIMD3(500, 500, 10)),
            bounds: ModelBounds(min: SIMD3(-600, -600, -200), max: SIMD3(600, 600, 200))
        )
        let forward = SIMD3<Float>(cosf(angle), 0, sinf(angle))
        let tilted = BodyAxes(forward: forward, right: SIMD3(0, -1, 0))
        let result = move(shape, by: forward * 10, axes: tilted, against: ramp)
        #expect(simd_distance(result.position, forward * 10) < 0.1, "\(result.position)")
        #expect(result.contacts.allSatisfy { !$0.isSteep })
        // A level body has its front end in the slope.
        let level = move(shape, by: forward * 10, against: ramp)
        #expect(simd_distance(level.position, forward * 10) > 5)
    }

    /// A skeever's nose meets a 20-unit kerb, below its step probe at 15.23 + 31 units: a
    /// step. An 80-unit wall is none.
    @Test(arguments: [(20, true), (80, false)] as [(Float, Bool)])
    func anEdgeBelowTheStepProbeIsAStep(height: Float, isStep: Bool) throws {
        let shape = try #require(LongBodyShape(halfExtents: SIMD3(15.23, 62.27, 28.42)))
        #expect(abs(shape.stepProbeHeight - 46.23) < 0.01)
        // The body's tip lies ahead of the end, 41.6 units up.
        let reach = height < 40 ? shape.endOffset + shape.endRadius : shape.tipOffset
        let edge = DynamicBodyScene.box(
            center: SIMD3(reach + 51, 0, height / 2), half: SIMD3(50, 200, height / 2)
        )
        let contacts = move(shape, by: SIMD3(5, 0, 0), against: edge).contacts
        #expect(!contacts.isEmpty)
        #expect(!CapsuleCollisionContact.steps(among: contacts).isEmpty == isStep)
    }

    /// A horse's step probe sits 31.82 + 31 = 62.8 units up: a 50-unit rock is a step, and a
    /// 130-unit rock a wall (docs/skyrim/physics/ground-and-water-contact.md#steps).
    @Test(arguments: [(50, true), (130, false)] as [(Float, Bool)])
    func aHorseStepsOverARockBelowItsProbe(height: Float, isStep: Bool) throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        #expect(abs(shape.stepProbeHeight - 62.82) < 0.01)
        let reach = shape.endOffset + shape.endRadius
        let rock = DynamicBodyScene.box(
            center: SIMD3(0, reach + 51, height / 2), half: SIMD3(200, 50, height / 2)
        )
        let contacts = move(
            shape, by: SIMD3(0, 5, 0), axes: BodyAxes(yaw: .pi / 2), against: rock
        ).contacts
        #expect(!contacts.isEmpty)
        #expect(!CapsuleCollisionContact.steps(among: contacts).isEmpty == isStep)
    }

    /// After a turn the tail of a skeever's back sits 3 units inside the wall behind it. It
    /// may walk away from that wall, and not deeper into it.
    @Test
    func aPartInsideAWallMayLeaveIt() throws {
        let shape = try #require(LongBodyShape(halfExtents: SIMD3(15.23, 62.27, 28.42)))
        let face = 3 - shape.tipOffset
        let wall = DynamicBodyScene.box(center: SIMD3(face - 50, 0, 40), half: SIMD3(50, 200, 40))
        #expect(move(shape, by: SIMD3(5, 0, 0), against: wall).position == SIMD3(5, 0, 0))
        let into = move(shape, by: SIMD3(-5, 0, 0), against: wall).position
        #expect(abs(into.x - 3) < 0.1, "position \(into)")
    }

    /// A human skeleton's bound gives the game's radius 18 and height 128; scale grows both.
    @Test
    func anUprightBoundGivesTheGamesCapsule() throws {
        let human = SIMD3<Float>(22, 14, 64)
        let capsule = try #require(PlayerCapsule.upright(halfExtents: human))
        #expect(capsule.radius == 18 && capsule.height == 128 && capsule.eyeHeight == 112)
        let giant = try #require(PlayerCapsule.upright(halfExtents: human, scale: 2))
        #expect(giant.radius == 36 && giant.height == 256)
        #expect(PlayerCapsule.upright(halfExtents: Self.horse) == nil)
    }
}
