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
