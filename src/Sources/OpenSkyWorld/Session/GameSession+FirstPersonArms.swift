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
        rig?.hold(session.rigs.playerProps.arms)
        updatePlayerFirstPersonPose()
        try admitFirstPersonRig(retiring: retiring)
    }

    /// Makes room for the arms as they are now, and lets go of what only the last ones used.
    func admitFirstPersonRig(retiring: [any MTLAllocation]) throws {
        let allocations = session.rigs.playerFirstPersonRig?.residencyAllocations ?? []
        if let rig = session.rigs.playerFirstPersonRig {
            try session.renderer.growRings(
                drawCount: session.renderer.scene
                    .drawCount + (session.rigs.playerBody?.render.drawCount ?? 0)
                    + rig.render.drawCount,
                instanceCount: session.renderer.scene
                    .instanceCount + (session.rigs.playerBody?.render.instanceCount ?? 0)
                    + rig.render.instanceCount
            )
            session.renderer.residencySet.addAllocations(allocations)
            session.renderer.residencySet.commit()
        }
        retire(retiring, keeping: allocations)
    }

    /// Puts the first-person eye where the game reads it: the arms rig's `Camera1st` on the
    /// body's root, or on the seat's in furniture, on a mount and in a vehicle. So a clip that
    /// moves the bone moves the view. The eye trails the body on its spring, which fades out
    /// on a mount and in a vehicle (docs/skyrim/camera/first-person.md#anchoring-the-rig).
    public func placeFirstPersonEye() {
        session.freeFlyCamera.roll = 0
        guard session.movementMode == .walk else {
            session.motion.eyeSpring.reset()
            return
        }
        let root = eyeRoot
        let body = SIMD3(root.columns.3.x, root.columns.3.y, root.columns.3.z)
        let trail = session.motion.eyeSpring.follow(
            body, dt: session.lastCameraDelta,
            isFading: session.motion.isEyeSpringFading
        )
        putEye(on: root, trail: trail)
    }

    /// Puts the eye on a seat that moved after this frame's camera step, as a cart does in
    /// the world step. The spring keeps its offset, because no time has passed.
    func followSeat() {
        guard
            session.movementMode == .walk, session.motion.playerSeat != nil,
            !session.dialogueCameraSteps.isDialogueCameraEngaged
        else { return }
        putEye(on: eyeRoot, trail: session.motion.eyeSpring.offset)
        updatePlayerFirstPersonPose()
    }

    /// The root the arms rig stands on: the seat's, or the body's on foot.
    private var eyeRoot: float4x4 {
        let scale = session.rigs.firstPersonScale
        return session.motion.playerSeat.map { $0 * MatrixMath.scale(uniform: scale) }
            ?? PlayerBody.transform(
                feetPosition: session.walkController.drawnFeetPosition,
                yaw: session.freeFlyCamera.yaw, scale: scale
            )
    }

    private func putEye(on root: float4x4, trail: SIMD3<Float>) {
        let bone = session.rigs.playerFirstPersonRig?.cameraBoneMatrix
        session.freeFlyCamera.position = FirstPersonCamera
            .eyePosition(root: root, cameraBone: bone) + trail
        if let seat = session.motion.playerSeat, session.motion.seatedLookRules?() != nil {
            faceSeatedView(seat: seat, cameraBone: bone)
        }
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
