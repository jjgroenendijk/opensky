// The session's half of the first-person arms: attach, place on the eye each frame, and
// the FOV policy. The renderer's half is `RendererFirstPersonArms.swift`.

import Metal
import OpenSkyFormatsCore
public import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import simd

extension GameSession.RigSteps {
    /// Attaches the assembled arms, sizing the draw rings for their groups and
    /// making their buffers resident, exactly as `setPlayerBody` does.
    public func setPlayerFirstPersonRig(_ rig: PlayerFirstPersonRig?) throws {
        let retiring = session.rigs.playerFirstPersonRig?.residencyAllocations ?? []
        session.rigs.playerFirstPersonRig = rig
        updatePlayerFirstPersonPose()
        if let rig {
            try session.renderer.growRings(
                drawCount: session.renderer.scene
                    .drawCount + (session.rigs.playerBody?.render.drawCount ?? 0)
                    + rig.render.drawCount,
                instanceCount: session.renderer.scene
                    .instanceCount + (session.rigs.playerBody?.render.instanceCount ?? 0)
                    + rig.render.instanceCount
            )
            session.renderer.residencySet.addAllocations(rig.residencyAllocations)
            session.renderer.residencySet.commit()
        }
        session.renderer.retireAllocations(retiring)
    }

    /// Puts the first-person eye where the game reads it: the arms rig's `Camera1st` on the
    /// body's root, so a clip that moves the bone moves the view. On foot the eye trails the
    /// body on its spring. A seat clip that leaves the bone at rest keeps the eye on the
    /// clip's head (docs/skyrim/camera/first-person.md#anchoring-the-rig).
    public func placeFirstPersonEye() {
        session.freeFlyCamera.roll = 0
        guard session.movementMode == .walk else {
            session.motion.eyeSpring.reset()
            return
        }
        let rig = session.rigs.playerFirstPersonRig
        let bone = rig?.cameraBoneMatrix
        let scale = session.rigs.firstPersonScale
        if let seat = session.motion.playerSeat {
            let moved = rig?.isCameraBoneAnimated == true
            let eye = FirstPersonCamera.eyePosition(
                root: seat * MatrixMath.scale(uniform: scale), cameraBone: bone
            )
            _ = session.motion.eyeSpring.follow(eye, dt: session.lastCameraDelta, linked: true)
            if session.motion.seatedLookRules?() != nil {
                faceSeatedView(seat: seat, cameraBone: bone)
            }
            guard session.motion.seatedHead == nil || moved else { return }
            session.freeFlyCamera.position = eye
            return
        }
        let root = PlayerBody.transform(
            feetPosition: session.walkController.drawnFeetPosition,
            yaw: session.freeFlyCamera.yaw, scale: scale
        )
        session.freeFlyCamera.position = session.motion.eyeSpring.follow(
            FirstPersonCamera.eyePosition(root: root, cameraBone: bone),
            dt: session.lastCameraDelta, linked: false
        )
    }

    /// Turns the view to the eye node's rotation, the seat's with the camera bone's, with
    /// the seated look's offset and pitch on top.
    private func faceSeatedView(seat: float4x4, cameraBone: float4x4?) {
        let node = seat * (cameraBone ?? matrix_identity_float4x4)
        let rotation = simd_float3x3(
            simd_normalize(SIMD3(node.columns.0.x, node.columns.0.y, node.columns.0.z)),
            simd_normalize(SIMD3(node.columns.1.x, node.columns.1.y, node.columns.1.z)),
            simd_normalize(SIMD3(node.columns.2.x, node.columns.2.y, node.columns.2.z))
        )
        let view = session.motion.seatedLook.view(eye: rotation)
        session.freeFlyCamera.face(forward: view.columns.1, up: view.columns.2)
    }

    /// Hangs the arms off this frame's eye.
    ///
    /// In third person and in fly mode the eye is not where the player is
    /// looking from, so the arms are left where they were rather than being
    /// dragged out to the orbit camera: they are not drawn there, and moving
    /// them would rebuild their draw groups every frame for nothing.
    public func updatePlayerFirstPersonPose() {
        guard
            let playerFirstPersonRig = session.rigs.playerFirstPersonRig,
            session.movementMode == .walk else { return }
        playerFirstPersonRig.place(
            eyePosition: session.freeFlyCamera.position,
            yaw: session.freeFlyCamera.yaw,
            pitch: session.freeFlyCamera.pitch,
            scale: session.rigs.firstPersonScale
        )
    }

    /// This frame's vertical FOV: the first-person setting in first person, else the world
    /// value. Vanilla applies it to the whole world, so it is one angle. A conversation
    /// always uses the world angle, because the dialogue camera is outside the head.
    public var sessionFOVYRadians: Float {
        session.dialogueCameraSteps.isDialogueCameraEngaged
            ? DialogueCamera.fovYRadians
            : session.dialogueCameraSteps.dialogueCameraRestoreFOVYRadians
    }

    /// Sets the first-person field of view and re-projects.
    public func setFirstPersonFOVY(radians: Float) {
        session.rigs.firstPersonCamera.setFOVY(radians: radians)
    }
}
