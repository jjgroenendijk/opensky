// The player's height and its race's height size the eye, the seat, and the speeds.

import Metal
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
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
        scale: Float?, mode: CameraMovementMode = .walk
    ) throws -> GameSession {
        let canvas = OffscreenCanvas(width: 64, height: 48, shaders: .packageFixture)
        let (device, library) = try canvas.resources()
        let session = try GameSession(
            view: OffscreenRendererFixture.pausedView(device: device, width: 64, height: 48),
            input: CameraInputState(),
            shaderLibrary: library
        )
        session.movementSteps.setMovementMode(mode)
        try session.rigSteps.setPlayerBody(scale.map(body))
        return session
    }

    private static func body(scale: Float) -> PlayerBody {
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
        return PlayerBody(
            assembly: ActorAssembly(
                actor: base, visual: visual, transform: matrix_identity_float4x4,
                models: [], skips: []
            ),
            animation: SkinnedPosePlayback(skeleton: skeleton, models: [])
        )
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
