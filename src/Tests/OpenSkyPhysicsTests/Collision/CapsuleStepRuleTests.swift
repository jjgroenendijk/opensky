// The step rule on synthetic faces: the height limit, the Stair flag, the probe against a mesh
// triangle and against a solid, and the wall that a step triangle belongs to.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct CapsuleStepRuleTests {
    private static let stair = FormID(0x5)
    private static let rule = CapsuleStepRule(
        probeHeight: 31, reach: 31 * 4 / 3, stairMaterials: [stair]
    )

    /// The contacts of a capsule that walked against `shape` in the plane x = 40.
    private static func contacts(
        _ shape: StaticCollisionShape, rule: CapsuleStepRule = rule
    ) -> [CapsuleCollisionContact] {
        CapsuleWorldCollider(capsule: .standard, stepRule: rule).move(
            from: SIMD3(20, 0, 0), displacement: SIMD3(6, 0, 0),
            query: DynamicBodyScene.query([shape])
        ).contacts
    }

    private static func riser(
        from bottom: Float, to top: Float, material: FormID? = nil
    ) -> StaticCollisionShape {
        DynamicBodyScene.quad(
            SIMD3(40, 400, bottom), SIMD3(40, -400, bottom),
            SIMD3(40, -400, top), SIMD3(40, 400, top), material: material
        )
    }

    /// The probe capsule of radius 3.5 at 31 units passes over a face up to 27.5 units high.
    @Test(arguments: [(27, true), (28, false), (200, false)] as [(Float, Bool)])
    func aMeshFaceBelowTheProbeIsAStep(top: Float, isStep: Bool) {
        let contacts = Self.contacts(Self.riser(from: 0, to: top))
        #expect(!contacts.isEmpty)
        #expect(!CapsuleCollisionContact.steps(among: contacts).isEmpty == isStep)
    }

    /// The ray at 31 units passes over a box up to that height.
    @Test(arguments: [(30, true), (32, false)] as [(Float, Bool)])
    func aSolidIsProbedWithARay(top: Float, isStep: Bool) {
        let box = DynamicBodyScene.box(
            center: SIMD3(70, 0, top / 2), half: SIMD3(30, 100, top / 2)
        )
        #expect(!CapsuleCollisionContact.steps(among: Self.contacts(box)).isEmpty == isStep)
    }

    /// A face that starts over the height limit is a wall, although the probe misses it.
    @Test func aContactAboveTheReachIsAWallExceptOnAStair() {
        #expect(CapsuleCollisionContact.steps(
            among: Self.contacts(Self.riser(from: 45, to: 60))
        ).isEmpty)
        #expect(!CapsuleCollisionContact.steps(
            among: Self.contacts(Self.riser(from: 45, to: 60, material: Self.stair))
        ).isEmpty)
        #expect(!CapsuleCollisionContact.steps(
            among: Self.contacts(Self.riser(from: 0, to: 200, material: Self.stair))
        ).isEmpty)
    }

    /// A stair's underside leans down to the walker. The player never climbs it.
    @Test func onlyOtherActorsClimbAnUnderside() {
        let underside = DynamicBodyScene.quad(
            SIMD3(62, 400, 0), SIMD3(62, -400, 0), SIMD3(42, -400, 120), SIMD3(42, 400, 120),
            material: Self.stair
        )
        #expect(CapsuleCollisionContact.steps(among: Self.contacts(underside)).isEmpty)
        let actors = CapsuleStepRule(
            probeHeight: 31, reach: 41.3, stairMaterials: [Self.stair], climbsUndersides: true
        )
        #expect(!CapsuleCollisionContact.steps(
            among: Self.contacts(underside, rule: actors)
        ).isEmpty)
    }

    /// Another character is never a step, and neither is a contact with no place.
    @Test func aCharacterIsAWall() {
        var body = Self.riser(from: 0, to: 20, material: Self.stair)
        body.isCharacterController = true
        #expect(CapsuleCollisionContact.steps(among: Self.contacts(body)).isEmpty)
        #expect(!Self.rule.isStep(
            CapsuleCollisionContact(normal: SIMD3(-1, 0, 0), depth: 0),
            on: Self.riser(from: 0, to: 20), feet: .zero,
            probe: StepProbeOrigin(.standard)
        ))
        #expect(CapsuleCollisionContact(normal: SIMD3(0, 0, 1), depth: 0).flatDirection == nil)
    }

    /// A long body's radius counts in its reach: 73.1 units for a horse.
    @Test func aHorseReachesHigher() throws {
        let horse = try #require(LongBodyShape(halfExtents: SIMD3(31.82, 103.29, 84.52)))
        #expect(abs(horse.stepProbeHeight - 62.8) < 0.1)
        #expect(abs(horse.stepReach - 73.1) < 0.1)
    }
}
