// The armatures the player's footstep sets come from: every part of the drawn body.

import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct PlayerBodyFootstepTests {
    @Test func everyPartOfTheBodyCountsWithTheSkinIncluded() {
        let base = FormID(0x7)
        let parts = [
            ResolvedBodyPart(
                origin: .outfit(FormID(0x20)), armature: FormID(0x900), modelPath: "boots.nif",
                firstPersonModelPath: nil, slots: .feet
            ),
            ResolvedBodyPart(
                origin: .skin(FormID(0x21)), armature: FormID(0x901), modelPath: "torso.nif",
                firstPersonModelPath: nil, slots: .body
            )
        ]
        let visual = ResolvedActorVisual(
            appearance: ResolvedActorAppearanceFixture.bare(base: base),
            skeletonPath: nil, skin: base, equippedSlots: [], parts: parts, attachments: [],
            usesRuntimeEquipment: false, faceGenMeshPath: nil, faceGenTintPath: nil, skips: []
        )
        let body = PlayerBody(
            assembly: ActorAssembly(
                actor: base, visual: visual, transform: matrix_identity_float4x4, models: [],
                skips: []
            ),
            animation: SkinnedPosePlayback(
                skeleton: HKASkeleton(name: nil, bones: [], parentIndices: [], referencePose: []),
                models: []
            )
        )
        #expect(body.footstepArmatures == [FormID(0x900), FormID(0x901)])
    }
}
