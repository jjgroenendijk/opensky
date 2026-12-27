// The place of a ragdoll's bones, which is not where their bodies' own frames start
// (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct RagdollBonePlaceTests {
    private static let bind: [float4x4] = [69, 110].map {
        MatrixMath.translation(SIMD3(0, 0, $0))
    }

    /// A pelvis 69 above the feet and a neck 41 above it, both of an actor at (1000, 2000, 0).
    private static func standing(turnedBy angle: Float = 0) throws -> RagdollInstance {
        let bones = ["NPC Pelvis [Pelv]", "NPC Neck [Neck]"].enumerated().map { index, name in
            RagdollBoneDefinition(
                boneName: name, boneIndex: index,
                body: RagdollFixture.definition(boneCount: 1, joints: []).bones[0].body,
                bindBoneMatrix: bind[index]
            )
        }
        return try #require(RagdollInstance(
            definition: RagdollDefinition(bones: bones, joints: []), animatedBoneMatrices: bind,
            actorToWorld: MatrixMath.translation(SIMD3(1000, 2000, 0))
                * MatrixMath.rotationX(radians: angle),
            blendDuration: 0.5, cell: .interior(FormID(0x20)), actor: FormID(0x101),
            key: .generated(1)
        ))
    }

    @Test func theRootIsThePelvisAndNotTheFeet() throws {
        let instance = try Self.standing()
        let root = try #require(instance.rootPose)
        #expect(simd_distance(root.position, SIMD3(1000, 2000, 69)) < 0.01)
        #expect(try #require(instance.lowestBoneHeight) > 68)
    }

    @Test func aLyingActorGetsUpFromItsPelvisToItsNeck() throws {
        let instance = try Self.standing(turnedBy: -.pi / 2)
        let pelvis = try #require(instance.position(ofBone: "NPC Pelvis [Pelv]"))
        let neck = try #require(instance.position(ofBone: "NPC Neck [Neck]"))
        #expect(simd_distance(pelvis, SIMD3(1000, 2069, 0)) < 0.01)
        #expect(simd_distance(neck, SIMD3(1000, 2110, 0)) < 0.01)
        #expect(instance.position(ofBone: "Tail") == nil)
    }
}
