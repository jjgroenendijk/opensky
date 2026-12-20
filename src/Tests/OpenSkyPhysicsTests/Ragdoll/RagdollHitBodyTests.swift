// A living actor's hit bodies placed where its animation holds the bones
// (docs/skyrim/physics/character-contacts.md).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct RagdollHitBodyTests {
    @Test func eachHitBodyFollowsItsAnimatedBoneAndAMissingBoneAddsNothing() throws {
        let box = DynamicBodyColliderShape(
            transform: matrix_identity_float4x4, geometry: .box(halfExtents: [4, 4, 4]),
            material: nil
        )
        let definition = RagdollDefinition(bones: (0 ..< 2).map { index in
            RagdollBoneDefinition(
                boneName: "Bone\(index)", boneIndex: index,
                body: DynamicBodyDefinition(volumes: [], mass: 1, colliderShapes: [box]),
                bindBoneMatrix: MatrixMath.translation(SIMD3(Float(index) * 24, 0, 0))
            )
        }, joints: [])
        let owner = HitBodyOwner(
            key: .generated(7), reference: FormID(0x300), cell: .interior(FormID(0x10))
        )
        let bind = definition.bones.map(\.bindBoneInverse.inverse)
        let animated = [bind[0], MatrixMath.translation(SIMD3(0, 0, 10)) * bind[1]]
        let actorToWorld = MatrixMath.translation(SIMD3(100, 0, 0))
        let shapes = definition.keyframedShapes(
            animatedBoneMatrices: animated, actorToWorld: actorToWorld, owner: owner
        )
        #expect(shapes.map(\.reference) == [FormID(0x300), FormID(0x300)])
        let centres = shapes.map(\.bounds.centre)
        try #require(centres.count == 2)
        #expect(simd_distance(centres[0], SIMD3(100, 0, 0)) < 0.01)
        #expect(simd_distance(centres[1], SIMD3(100, 0, 10)) < 0.01)
        let partial = definition.keyframedShapes(
            animatedBoneMatrices: [animated[0]], actorToWorld: actorToWorld, owner: owner
        )
        #expect(partial.count == 1)
    }
}
