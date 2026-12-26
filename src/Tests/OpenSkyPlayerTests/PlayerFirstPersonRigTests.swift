// The first-person rig finds its camera bone by name, and a rig without one keeps none.

import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct PlayerFirstPersonRigTests {
    private static func skeleton(_ bones: [String]) -> HKASkeleton {
        HKASkeleton(
            name: nil,
            bones: bones.map { HKABone(name: $0, lockTranslation: false) },
            parentIndices: bones.indices.map { $0 - 1 },
            referencePose: bones.map { _ in HKABonePose(transform: matrix_identity_float4x4) }
        )
    }

    private static func assembly(
        heightScale: Float = 1
    ) -> ActorAssembly<ActorRenderAsset> {
        let base = FormID(0x7)
        var visual = ResolvedActorVisual(
            appearance: ResolvedActorAppearanceFixture.bare(base: base),
            skeletonPath: nil, skin: base, equippedSlots: [], parts: [], attachments: [],
            usesRuntimeEquipment: false, faceGenMeshPath: nil, faceGenTintPath: nil, skips: []
        )
        visual.heightScale = heightScale
        return ActorAssembly(
            actor: base, visual: visual, transform: matrix_identity_float4x4, models: [],
            skips: []
        )
    }

    private static func rig(bones: [String]) -> PlayerFirstPersonRig {
        PlayerFirstPersonRig(
            assembly: assembly(),
            animation: SkinnedPosePlayback(skeleton: skeleton(bones), models: [])
        )
    }

    @Test func theRigFindsItsCameraBone() {
        let rig = Self.rig(bones: ["NPC Root [Root]", FirstPersonCamera.cameraBoneName])
        #expect(rig.cameraBoneIndex == 1)
        #expect(rig.render.opaque.isEmpty)
    }

    @Test func aRigWithoutACameraBoneKeepsNone() {
        #expect(Self.rig(bones: ["NPC Root [Root]"]).cameraBoneIndex == nil)
    }

    @Test func theCameraControlBonesHeightWidensTheView() {
        let bones = ["NPC Root [Root]", "Camera Control"]
        let pose = SkinnedPoseBuffer()
        let playback = SkinnedPosePlayback(
            skeleton: Self.skeleton(bones), pose: pose, models: []
        )
        #expect(playback.fieldOfViewOffset == 0)
        let raised = HKABonePose(
            translation: SIMD3(1, 2, 7.5), rotation: BehaviorPoseMath.identityRotation,
            scale: SIMD3(repeating: 1)
        )
        pose.publish([raised, raised])
        #expect(playback.fieldOfViewOffset == 7.5)
    }

    @Test func aSkeletonWithoutCameraControlLeavesTheViewAlone() {
        let playback = SkinnedPosePlayback(skeleton: Self.skeleton(["NPC Root [Root]"]), models: [])
        #expect(playback.fieldOfViewOffset == 0)
    }

    @Test func aBuiltRigPosesBothViewsThroughTheGivenBuffers() {
        let rig = PlayerRenderRig(assembly: Self.assembly())
        let bodyPose = SkinnedPoseBuffer()
        let armsPose = SkinnedPoseBuffer()
        let body = PlayerBody(
            rig: rig, skeleton: Self.skeleton(["NPC Root [Root]"]), pose: bodyPose
        )
        let arms = PlayerFirstPersonRig(
            rig: rig, skeleton: Self.skeleton([FirstPersonCamera.cameraBoneName]), pose: armsPose
        )
        #expect(body.animation.pose === bodyPose)
        #expect(arms.animation.pose === armsPose)
        #expect(arms.cameraBoneIndex == 0)
    }

    /// The camera orbits at the `Camera3rd` bone's height in the pose now shown.
    @Test func theBodyReadsTheOrbitHeightFromItsCameraBone() {
        let pose = SkinnedPoseBuffer()
        let skeleton = Self.skeleton(["NPC Root [Root]", ResolvedActorVisual.orbitNodeName])
        let body = PlayerBody(
            rig: PlayerRenderRig(assembly: Self.assembly()), skeleton: skeleton, pose: pose
        )
        #expect(body.pivotHeight == ThirdPersonCamera.humanPivotHeight, "no pose yet")
        pose.publish([4, 128.04].map {
            HKABonePose(transform: MatrixMath.translation(SIMD3(0, 0, $0)))
        })
        #expect(abs(body.pivotHeight - 132.04) < 0.001)
    }

    @Test func aRigWithoutTheBoneOrbitsAtTheSkeletonFilesNode() {
        var assembly = Self.assembly()
        assembly.orbitNodeHeight = 132.04
        let body = PlayerBody(
            rig: PlayerRenderRig(assembly: assembly),
            skeleton: Self.skeleton(["NPC Root [Root]"]), pose: SkinnedPoseBuffer()
        )
        #expect(body.pivotHeight == 132.04)
    }

    /// A High Elf man (1.08) grows the body only; a Breton woman (0.95) shrinks both views.
    @Test(arguments: [(1.08, 1), (0.95, 0.95)] as [(Float, Float)])
    func theBodyTakesTheFullScaleAndTheFirstPersonAtMostOne(full: Float, firstPerson: Float) {
        let body = PlayerBody(
            rig: PlayerRenderRig(assembly: Self.assembly(heightScale: full)),
            skeleton: Self.skeleton(["NPC Root [Root]"]), pose: SkinnedPoseBuffer()
        )
        #expect(body.firstPersonScale == firstPerson)
        body.place(feetPosition: SIMD3(10, 20, 30), yaw: .pi / 2)
        let head = body.transform * SIMD4(0, 0, 100, 1)
        #expect(simd_length(head - SIMD4(10, 20, 30 + 100 * full, 1)) < 0.001)
        body.place(at: MatrixMath.translation(SIMD3(0, 0, 50)))
        #expect(abs((body.transform * SIMD4(0, 0, 100, 1)).z - (50 + 100 * full)) < 0.001)
    }

    /// The smaller arms still hang from the eye.
    @Test func aScaledRigKeepsItsCameraBoneOnTheEye() {
        let rig = Self.rig(bones: [FirstPersonCamera.cameraBoneName])
        rig.animation.pose.publish([
            HKABonePose(transform: MatrixMath.translation(SIMD3(0, 0, 120.5)))
        ])
        rig.place(eyePosition: SIMD3(5, 6, 200), yaw: 0.3, pitch: 0, scale: 0.95)
        let eye = rig.transform * SIMD4(0, 0, 120.5, 1)
        #expect(simd_length(eye - SIMD4(5, 6, 200, 1)) < 0.001)
        #expect(abs(rig.transform.columns.3.z - (200 - 120.5 * 0.95)) < 0.001)
    }
}
