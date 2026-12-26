// The first-person eye of a seated player: `Camera1st` on the seat's root, on a spring that a
// vehicle link fades out.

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
struct SeatedEyeTests {
    private static let seat = MatrixMath.translation(SIMD3(100, 200, 50))

    /// A first-person session whose arms hold `Camera1st` at `bone`.
    static func session(bone: SIMD3<Float>) throws -> GameSession {
        let canvas = OffscreenCanvas(width: 64, height: 48, shaders: .packageFixture)
        let (device, library) = try canvas.resources()
        let session = try GameSession(
            view: OffscreenRendererFixture.pausedView(device: device, width: 64, height: 48),
            input: CameraInputState(),
            shaderLibrary: library
        )
        session.movementSteps.setMovementMode(.walk)
        session.rigs.playerFirstPersonRig = arms(bone: bone)
        session.lastCameraDelta = 1 / 60
        return session
    }

    private static func pose(at place: SIMD3<Float>) -> HKABonePose {
        HKABonePose(
            translation: place, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), scale: .one
        )
    }

    private static func arms(bone: SIMD3<Float>) -> PlayerFirstPersonRig {
        let base = FormID(0x7)
        let skeleton = HKASkeleton(
            name: nil,
            bones: [HKABone(name: FirstPersonCamera.cameraBoneName, lockTranslation: false)],
            parentIndices: [-1],
            referencePose: [pose(at: .zero)]
        )
        let assembly = ActorAssembly<ActorRenderAsset>(
            actor: base,
            visual: ResolvedActorVisual(
                appearance: ResolvedActorAppearanceFixture.bare(base: base),
                skeletonPath: nil, skin: base, equippedSlots: [], parts: [], attachments: [],
                usesRuntimeEquipment: false, faceGenMeshPath: nil, faceGenTintPath: nil, skips: []
            ),
            transform: matrix_identity_float4x4, models: [], skips: []
        )
        let animation = SkinnedPosePlayback(skeleton: skeleton, models: [])
        animation.pose.publish([pose(at: bone)])
        return PlayerFirstPersonRig(assembly: assembly, animation: animation)
    }

    /// The seat clip's head bone does not move the eye, at rest or not.
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [SIMD3<Float>(0, 0, 120.5), SIMD3<Float>(-43.8, -104, 187.6)]
    )
    func theEyeIsTheCameraBoneOnTheSeat(bone: SIMD3<Float>) throws {
        let session = try Self.session(bone: bone)
        session.movementSteps.seatPlayer(at: Self.seat, head: SIMD3(0, 10, 80))
        session.motion.eyeSpring.reset()
        session.rigSteps.placeFirstPersonEye()
        #expect(simd_distance(
            session.freeFlyCamera.position, SIMD3(100, 200, 50) + bone
        ) < 0.01)
    }

    /// A cart moves in the world step, after the camera step: the eye stays on the camera bone.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aSeatThatMovesLaterInTheFrameTakesTheEyeAlong() throws {
        let bone = SIMD3<Float>(-43.8, -104, 187.6)
        let session = try Self.session(bone: bone)
        session.motion.seatedLookRules = {
            SeatedLookRules(lookingEnabled: true, sittingAngleLimit: 0, lookDownLimit: 0.7)
        }
        session.movementSteps.seatPlayer(at: Self.seat, head: SIMD3(0, 10, 80))
        session.motion.eyeSpring.reset()
        session.rigSteps.placeFirstPersonEye()
        let turned = Self.seat * MatrixMath.translation(SIMD3(3, 0, 0))
            * MatrixMath.rotationZ(radians: 0.2)
        session.movementSteps.seatPlayer(at: turned, head: SIMD3(0, 10, 80))
        let eye = turned * SIMD4(bone, 1)
        #expect(simd_distance(
            session.freeFlyCamera.position, SIMD3(eye.x, eye.y, eye.z)
        ) < 0.01)
        let forward = turned.columns.1
        #expect(simd_distance(
            session.freeFlyCamera.forward, SIMD3(forward.x, forward.y, forward.z)
        ) < 1e-4)
    }

    /// A player that leaves the border region is back at its last good place after the frame.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aBorderRegionPutsThePlayerBack() throws {
        let session = try Self.session(bone: SIMD3(0, 0, 120.5))
        session.motion.border = BorderHold(outlines: [[
            SIMD2(0, 0), SIMD2(100, 0), SIMD2(100, 100), SIMD2(0, 100)
        ]])
        var notices = 0
        session.motion.onBorderReached = { notices += 1 }
        session.movementSteps.placePlayerFeet(at: SIMD3(50, 60, 0))
        session.movementSteps.advanceCamera()
        #expect(notices == 0)
        session.movementSteps.placePlayerFeet(at: SIMD3(150, 60, 0))
        session.movementSteps.advanceCamera()
        let feet = session.walkController.feetPosition
        #expect(SIMD2(feet.x, feet.y) == SIMD2(50, 60))
        #expect(session.walkController.isHeldAtEdge)
        #expect(notices == 1)
    }

    /// A chair keeps the spring; the seat of a vehicle link fades it.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: [true, false])
    func onlyAVehicleLinkFadesTheSpring(linked: Bool) throws {
        let session = try Self.session(bone: SIMD3(0, 0, 120.5))
        if linked {
            session.motion.seatedLookRules = {
                SeatedLookRules(lookingEnabled: true, sittingAngleLimit: 0, lookDownLimit: 0.7)
            }
        }
        session.motion.eyeSpring.reset()
        session.motion.playerSeat = Self.seat
        session.rigSteps.placeFirstPersonEye()
        #expect((session.motion.eyeSpring.weight < 1) == linked)
        session.motion.playerSeat = Self.seat * MatrixMath.translation(SIMD3(0, 0, 20))
        session.rigSteps.placeFirstPersonEye()
        #expect(session.motion.eyeSpringOffset.z < 0)
        #expect(session.freeFlyCamera.position.z < 190.5)
    }
}
