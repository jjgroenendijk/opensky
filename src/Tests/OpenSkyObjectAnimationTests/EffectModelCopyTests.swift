// A posed copy of an effect model poses its own buffer over the effect's rig.

import OpenSkyBehavior
import OpenSkyEffects
import OpenSkyFormatsAnimation
@testable import OpenSkyObjectAnimation
import OpenSkyPlayer
@testable import OpenSkyRendering
import simd
import Testing

@MainActor
struct EffectModelCopyTests {
    @Test func aCopyPosesItsOwnBufferOverTheRig() {
        let skeleton = HKASkeleton(
            name: nil,
            bones: [HKABone(name: "FXRoot", lockTranslation: false)],
            parentIndices: [-1],
            referencePose: [HKABonePose(transform: matrix_identity_float4x4)]
        )
        let make: EffectModelPoser.MakePlayback = {
            SkinnedPosePlayback(skeleton: $0, pose: $1, models: [$2])
        }
        let first = EffectModelPoser.Copy(
            model: RenderModel(meshes: [], renderMaterials: []), skeleton: skeleton,
            makePlayback: make
        )
        let second = EffectModelPoser.Copy(
            model: RenderModel(meshes: [], renderMaterials: []), skeleton: skeleton,
            makePlayback: make
        )
        let playback = first.playback as? SkinnedPosePlayback
        #expect(playback?.skeleton.boneNames == ["FXRoot"])
        #expect(playback?.pose === first.pose)
        #expect(first.pose !== second.pose)
    }

    @Test func aPoserWithNoModelsBuildsNoPlayback() {
        let world = FakeEffectWorld()
        var built = 0
        let poser = EffectModelPoser(
            files: { nil }, meshes: { nil },
            graphs: EffectGraphCoordinator(world: world, files: { nil }),
            makePlayback: { skeleton, pose, model in
                built += 1
                return SkinnedPosePlayback(skeleton: skeleton, pose: pose, models: [model])
            }
        )
        #expect(poser.pose([], deltaTime: 0.1).isEmpty)
        #expect(!poser.raise("StopEffect", onEffect: 1))
        #expect(poser.graphStatus(ofEffect: 1, model: "fx.nif") == .noGraph)
        poser.skip(1, onEffect: 1)
        #expect(!poser.hasSent("EndAnim", fromEffect: 1))
        #expect(built == 0)
    }
}
