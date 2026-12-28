// The line of an arrow against the bodies of a carried model and of a skeleton.
// See docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct CarriedModelBodyTests {
    /// A line along +y that starts at `x`, 256 units before the origin.
    private static func line(x: Float = 0) -> RaySegment {
        RaySegment(
            origin: SIMD3(x, -256, 0), direction: SIMD3(0, 1, 0), maximumDistance: 512
        )
    }

    /// The Iron Shield's box, turned a quarter so its thin side faces the line.
    @Test func aLineEntersATurnedBox() throws {
        let shield = try #require(CarriedModelFixture.box(halfExtents: SIMD3(18.9, 18.9, 2.2)))
        let node = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)))
        let hit = try #require(shield.firstHit(along: Self.line(), nodeToWorld: node))
        #expect(abs(hit.distance - 253.8) < 0.01)
        #expect(hit.normal.y < -0.99)
        #expect(shield.firstHit(along: Self.line(x: 18), nodeToWorld: node) != nil)
        #expect(shield.firstHit(along: Self.line(x: 19.5), nodeToWorld: node) == nil)
        let short = RaySegment(
            origin: SIMD3(0, -256, 0), direction: SIMD3(0, 1, 0), maximumDistance: 100
        )
        #expect(shield.firstHit(along: short, nodeToWorld: node) == nil)
    }

    @Test func theScaleOfTheActorScalesTheBody() throws {
        let shield = try #require(CarriedModelFixture.box(
            halfExtents: SIMD3(10, 10, 10), at: SIMD3(20, 0, 0), scale: 2
        ))
        let node = matrix_identity_float4x4
        #expect(shield.firstHit(along: Self.line(x: 55), nodeToWorld: node) != nil)
        #expect(shield.firstHit(along: Self.line(x: 15), nodeToWorld: node) == nil)
    }

    @Test func aLineTouchesARoundBody() throws {
        let model = CarriedModelFixture.model(.sphere(radius: 10))
        let ball = try #require(CarriedModelBody(model: model, scale: 1))
        let node = MatrixMath.translation(SIMD3(0, 50, 0))
        let hit = try #require(ball.firstHit(along: Self.line(), nodeToWorld: node))
        #expect(abs(hit.distance - 296) < 0.05)
        #expect(hit.normal.y < -0.99)
        #expect(ball.firstHit(along: Self.line(x: 11), nodeToWorld: node) == nil)
        let inside = RaySegment(
            origin: SIMD3(0, 50, 0), direction: SIMD3(0, 1, 0), maximumDistance: 10
        )
        #expect(ball.firstHit(along: inside, nodeToWorld: node)?.distance == 0)
    }

    @Test func aModelWithoutASolidBodyCarriesNone() {
        let phantom = CarriedModelFixture.model(.sphere(radius: 10), carrier: .shapePhantom)
        #expect(CarriedModelBody(model: phantom, scale: 1) == nil)
        let solid = CarriedModelFixture.model(.sphere(radius: 10))
        #expect(CarriedModelBody(model: solid, scale: 0) == nil)
    }

    @Test func theMaterialComesFromTheShape() throws {
        let steel = MaterialType(formID: FormID(0x77), materialName: "MaterialShieldHeavy")
        let model = CarriedModelFixture.model(
            .box(halfExtents: SIMD3(5, 5, 5)), material: steel.havokMaterial
        )
        let shield = try #require(CarriedModelBody(
            model: model, scale: 1,
            materials: MaterialTypeIndex(materials: [steel], landTextureMaterials: [:])
        ))
        let hit = shield.firstHit(along: Self.line(), nodeToWorld: matrix_identity_float4x4)
        #expect(hit?.material == FormID(0x77))
    }

    @Test func aLineMeetsThePosedBonesOfASkeleton() throws {
        let definition = RagdollFixture.definition(boneCount: 2, joints: [])
        let bind = definition.bones.map(\.bindBoneMatrix)
        let hit = try #require(definition.firstHit(
            along: Self.line(), animatedBoneMatrices: bind,
            actorToWorld: MatrixMath.translation(SIMD3(0, 30, 0))
        ))
        #expect(hit.distance > 250 && hit.distance < 286)
        #expect(hit.material == nil)
        #expect(definition.firstHit(
            along: Self.line(x: 500), animatedBoneMatrices: bind,
            actorToWorld: matrix_identity_float4x4
        ) == nil)
    }
}
