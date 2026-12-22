// The loaded cells follow the player's own view, not a cinematic or map camera.

import Foundation
import Metal
import MetalKit
import OpenSkyEngineTesting
import OpenSkyRenderCore
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct PlayerViewPositionTests {
    private static let device: (any MTLDevice)? = {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            device.supportsFamily(.metal4) else { return nil }
        return device
    }()

    private static var hasMetal4Device: Bool {
        device != nil
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func mapCameraLeavesThePlayerViewInPlace() throws {
        let session = try Self.makeSession()
        let player = SIMD3<Float>(18140, -12330, -4556)
        session.freeFlyCamera.position = player
        // A world map camera: 50000 up and pitched, about ten cells south.
        let eye = player + SIMD3<Float>(0, -42000, 50000)
        session.setCinematicCamera(
            CinematicCameraPose(eye: eye, lookAt: player, avoidsGeometry: false)
        )
        #expect(session.freeFlyCamera.position == eye)
        #expect(session.dialogueCameraSteps.playerViewPosition == player)
        session.setCinematicCamera(nil)
        #expect(session.dialogueCameraSteps.playerViewPosition == player)
    }

    /// The fade sweep goes on to where the camera wanted the eye, and ends at the wall that
    /// pulled the camera in.
    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func theFadeSweepEndsAtTheWallBehindThePlayer() throws {
        let session = try Self.makeSession()
        let wall = DynamicBodyScene.quad(
            SIMD3(-60, -400, -400), SIMD3(-60, 400, -400),
            SIMD3(-60, 400, 400), SIMD3(-60, -400, 400)
        )
        session.motion.collisionQuery = DynamicBodyScene.candidateQuery([wall])
        session.movementSteps.setMovementMode(.thirdPerson)
        session.freeFlyCamera.yaw = 0
        session.freeFlyCamera.pitch = 0
        session.movementSteps.placePlayerFeet(at: .zero)
        let eye = session.freeFlyCamera.position
        let alone = try #require(session.dialogueCameraSteps.actorCameraScene(eye: eye))
        #expect(alone.blocker == nil)
        session.actorCameraBodies = [ActorCameraFade.Candidate(formID: 7, bodies: [])]
        let scene = try #require(session.dialogueCameraSteps.actorCameraScene(eye: eye))
        #expect(scene.eye.x > -60)
        #expect(scene.wantedEye.x < -100)
        #expect(abs((scene.blocker?.contact.x ?? 0) + 60) < 1)
    }

    @MainActor
    private static func makeSession() throws -> GameSession {
        let device = try #require(self.device)
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        return try GameSession(
            view: view,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }
}
