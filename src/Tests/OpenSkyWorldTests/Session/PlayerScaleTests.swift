// The player's height and its race's height size the eye, the seat, and the speeds.

import Metal
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct PlayerScaleTests {
    /// A session in `mode` whose player has `scale`; nil leaves it without a body.
    private static func session(
        scale: Float?, bodySize: SIMD3<Float>? = nil, mode: CameraMovementMode = .walk
    ) throws -> GameSession {
        let canvas = OffscreenCanvas(width: 64, height: 48, shaders: .packageFixture)
        let (device, library) = try canvas.resources()
        let session = try GameSession(
            view: OffscreenRendererFixture.pausedView(device: device, width: 64, height: 48),
            input: CameraInputState(),
            shaderLibrary: library
        )
        session.movementSteps.setMovementMode(mode)
        try session.rigSteps.setPlayerBody(scale.map { body(scale: $0, size: bodySize) })
        return session
    }

    static func body(
        scale: Float, size: SIMD3<Float>? = nil, animation: SkinnedPosePlayback? = nil
    ) -> PlayerBody {
        let base = FormID(0x7)
        var visual = ResolvedActorVisual(
            appearance: ResolvedActorAppearanceFixture.bare(base: base),
            skeletonPath: nil, skin: base, equippedSlots: [], parts: [], attachments: [],
            usesRuntimeEquipment: false, faceGenMeshPath: nil, faceGenTintPath: nil, skips: []
        )
        visual.heightScale = scale
        let skeleton = HKASkeleton(
            name: nil,
            bones: [HKABone(name: "NPC Root [Root]", lockTranslation: false)],
            parentIndices: [-1],
            referencePose: [HKABonePose(
                translation: .zero, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), scale: .one
            )]
        )
        var assembly = ActorAssembly<ActorRenderAsset>(
            actor: base, visual: visual, transform: matrix_identity_float4x4,
            models: [], skips: []
        )
        assembly.bodySize = size
        return PlayerBody(
            assembly: assembly,
            animation: animation ?? SkinnedPosePlayback(skeleton: skeleton, models: [])
        )
    }

    /// While an animation object hangs on the player, the view key does nothing.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aHeldObjectLocksTheView() throws {
        let session = try Self.session(scale: 1)
        let input = try #require(session.input)
        session.rigSteps.setPlayerProps(PlayerHeldModels(
            body: [RenderModel(meshes: [], renderMaterials: [])], locksView: true
        ))
        for isLocked in [true, false] {
            input.pressPointOfView()
            session.movementSteps.advanceCamera()
            input.releasePointOfView()
            session.movementSteps.advanceCamera()
            #expect((session.movementMode == .walk) == isLocked)
            session.rigSteps.setPlayerProps(PlayerHeldModels())
        }
    }

    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [(nil, 1), (0.95, 0.95), (1.08, 1.08)] as [(Float?, Float)]
    )
    func thePlayersSpeedsTakeTheFullScale(scale: Float?, expected: Float) throws {
        let session = try Self.session(scale: scale)
        session.movementSteps.advanceCamera()
        #expect(session.locomotion.movement.multiplier == expected)
    }

    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [(0.95, 114.475), (1.08, 120.5)] as [(Float, Float)]
    )
    func theFirstPersonEyeShrinksButNeverRises(scale: Float, height: Float) throws {
        let session = try Self.session(scale: scale)
        session.motion.eyeSpring.reset()
        session.rigSteps.placeFirstPersonEye()
        let feet = session.walkController.drawnFeetPosition
        #expect(abs(session.freeFlyCamera.position.z - feet.z - height) < 0.01)
    }

    /// A male Vampire Lord's bound of (44, 28, 145) at 1.08 grows, and a race change back
    /// brings the human capsule again.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theCapsuleFollowsTheBodyAndTheRace() throws {
        let session = try Self.session(scale: 1.08, bodySize: SIMD3(44, 28, 145))
        session.motion.playerBodySizing = { .creature }
        session.movementSteps.advanceCamera()
        #expect(abs(session.walkController.capsule.radius - 19.44) < 0.001)
        #expect(abs(session.walkController.capsule.height - 156.6) < 0.001)
        #expect(abs(session.walkController.configuration.stepHeight.value - 33.48) < 0.001)
        #expect(session.locomotion.actorScale == 1.08)

        session.motion.playerBodySizing = { .person }
        try session.rigSteps.setPlayerBody(Self.body(scale: 1.03, size: SIMD3(44, 28, 128)))
        session.movementSteps.advanceCamera()
        #expect(session.walkController.capsule.radius == 18)
        #expect(session.walkController.capsule.height == 128)
        #expect(session.walkController.configuration.stepHeight.value == 31)
        #expect(session.locomotion.actorScale == 1.03)
    }

    /// The seat idle's `head` bone is in the unscaled root's space.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aSeatedHeadTakesTheFirstPersonScale() throws {
        let session = try Self.session(scale: 0.95)
        session.movementSteps.seatPlayer(
            at: MatrixMath.translation(SIMD3(0, 0, 50)), head: SIMD3(0, 0, 80)
        )
        #expect(session.motion.seatedHead == SIMD3(0, 0, 80 * 0.95))
    }

    /// The camera's node height is read from the unscaled skeleton.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theThirdPersonPivotIgnoresTheScale() throws {
        let session = try Self.session(scale: 0.95, mode: .thirdPerson)
        #expect(session.rigs.thirdPersonPivot(feet: .zero).z == ThirdPersonCamera.humanPivotHeight)
    }
}

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct SessionRigsScaleTests {
    /// The body has the full scale, the first-person view at most 1, and the camera's node
    /// is not scaled.
    @Test func theRigsReadTheScaleFromTheBody() {
        let rigs = SessionRigs()
        #expect(rigs.playerScale == 1)
        #expect(rigs.firstPersonScale == 1)
        rigs.playerBody = PlayerScaleTests.body(scale: 1.08)
        #expect(rigs.playerScale == 1.08)
        #expect(rigs.firstPersonScale == 1)
        rigs.playerBody = PlayerScaleTests.body(scale: 0.95)
        #expect(rigs.firstPersonScale == 0.95)
        #expect(rigs.thirdPersonPivot(feet: SIMD3(1, 2, 3)) == SIMD3(1, 2, 124))
    }
}
