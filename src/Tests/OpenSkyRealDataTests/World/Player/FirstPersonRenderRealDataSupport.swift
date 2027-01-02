// Helpers for `FirstPersonRenderRealDataTests`: driving the bridge, placing the
// rigs, and turning a rendered texture into pixels and a capture in `.logs/`.

import CoreGraphics
import Foundation
import Metal
import MetalKit
import OpenSkyActorPresentation
import OpenSkyBehavior
@testable import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

extension FirstPersonRenderRealDataTests {
    // MARK: - Driving

    /// Steps the bridge once at a fixed capsule pose. Both graphs advance:
    /// there is one `plan` call and it feeds both (LocomotionBridgeFirstPerson).
    static func drive(
        _ assembled: PlayerBodyFixture.Assembled,
        feet: SIMD3<Float>,
        input: CameraInput
    ) {
        // The app hands the graphs the eye pose before every step.
        let eye = FreeFlyCamera(
            position: feet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight), yaw: 0, pitch: 0
        )
        assembled.bridge.actorState.setCamera(
            position: eye.position, forward: eye.forward, pitch: eye.pitch
        )
        assembled.bridge.acceptFrame(input)
        _ = assembled.bridge.plan(LocomotionStepState(
            feetPosition: feet,
            verticalVelocity: 0,
            isGrounded: true,
            yaw: 0,
            dt: WalkController.fixedTimeStep
        ))
    }

    /// `iRightHandType` for fists and for a one-handed sword.
    static let fistsHandType: Int32 = 0
    static let swordHandType: Int32 = 1

    /// Draws the weapon the way the melee runtime does, then steps two seconds so the
    /// equip clip ends in the drawn idle.
    static func drawWeapon(
        _ assembled: PlayerBodyFixture.Assembled,
        feet: SIMD3<Float>,
        handType: Int32
    ) {
        assembled.bridge.actorState.rightHandType = handType
        assembled.bridge.actorState.heldRightHandType = handType
        assembled.bridge.write(.int(handType), to: CombatGraphNames.rightHandType)
        assembled.bridge.raise(CombatGraphNames.weapEquip)
        for _ in 0 ..< 240 {
            drive(assembled, feet: feet, input: CameraInput(dt: 1.0 / 120))
            // The weapon is in the hand from the clip's own mark on, as in the melee runtime.
            if assembled.bridge.status.recentGraphEvents.contains(CombatGraphNames.weaponDraw) {
                assembled.bridge.actorState.weaponDrawn = true
                assembled.body.animation.weaponsDrawn = true
                assembled.arms.animation.weaponsDrawn = true
            }
        }
    }

    @MainActor
    static func place(
        _ assembled: PlayerBodyFixture.Assembled,
        gameSession: GameSession,
        feet: SIMD3<Float>
    ) {
        assembled.body.place(feetPosition: feet, yaw: gameSession.freeFlyCamera.yaw)
        assembled.body.animation.update(at: 0)
        assembled.arms.animation.update(at: 0)
        assembled.arms.place(
            eyePosition: feet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight),
            yaw: gameSession.freeFlyCamera.yaw,
            pitch: gameSession.freeFlyCamera.pitch
        )
    }

    /// Puts the eye where walk mode puts it, looking level — the same pose
    /// `GameSession.advanceCamera` produces, so the capture is what the app shows.
    @MainActor
    static func frameFirstPerson(_ gameSession: GameSession, feet: SIMD3<Float>) {
        gameSession.freeFlyCamera = FreeFlyCamera(
            position: feet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight),
            yaw: 0,
            pitch: 0
        )
        gameSession.movementSteps.setMovementMode(.walk)
    }

    static func droppedPieces(_ rig: PlayerFirstPersonRig) -> Int {
        rig.assembly.skips.count {
            guard case let .appearance(skip) = $0.subject else { return false }
            return skip.reason == .noFirstPersonModel
        }
    }

    // MARK: - Rendering

    @MainActor
    static func makeSession(
        device: any MTLDevice,
        scene: CellScene,
        bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    ) throws -> GameSession {
        let view = MTKView(
            frame: CGRect(x: 0, y: 0, width: size, height: size), device: device
        )
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        return try GameSession(
            view: view,
            scene: scene.renderScene,
            camera: SceneCamera.framing(bounds: bounds)
        )
    }

    @MainActor
    static func frame(_ renderer: Renderer) throws -> [UInt8] {
        let texture = try renderer.renderOffscreen(width: size, height: size)
        return RenderedPixels.read(texture)
    }

    static func changedPixels(_ lhs: [UInt8], _ rhs: [UInt8]) -> Int {
        RenderedPixels.changedCount(lhs, rhs)
    }

    /// Writes one square capture into gitignored `.logs/`; the frame embeds game assets.
    static func writePNG(_ pixels: [UInt8], name: String, size: Int = size) throws {
        try RenderedPixels.writePNG(
            pixels, width: size, height: size,
            to: PlayerBodyFixture.logsDirectory().appending(path: name)
        )
    }
}
