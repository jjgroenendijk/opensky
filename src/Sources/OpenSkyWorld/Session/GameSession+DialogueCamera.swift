// The renderer half of the dialogue camera: engage the override, resolve it per
// input frame, and restore the player's view afterwards. The override writes
// `freeFlyCamera`, the one pose every pass reads, and remembers the old pose.
// It is undone before simulation each frame and re-applied after, so
// `WalkController` never turns the player to the dialogue pose.
// `movementMode` never changes.

import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

extension GameSession.DialogueCameraSteps {
    /// What the actor camera fade tests this frame: the sweep from the player's orbit point
    /// to `eye`, the published actors, and the player. Nil in the free camera.
    func actorCameraScene(eye: SIMD3<Float>) -> ActorCameraFade.Scene? {
        guard session.movementMode.isPlayerControlled else { return nil }
        let feet = session.walkController.feetPosition
        let capsule = session.walkController.capsule
        let target = ActorCameraFade.Target(
            formID: PlayerBody.referenceFormID, feet: feet, radius: capsule.radius,
            height: capsule.height, seatedHead: session.motion.seatedHeadInWorld
        )
        var scene = ActorCameraFade.Scene(
            camera: session.movementMode == .thirdPerson ? .startsFades : .holdsFades,
            eye: eye, pivot: session.motion.playerMount?.viewPivot
                ?? session.rigs.thirdPersonPivot(feet: feet),
            actors: session.actorCameraBodies, target: target
        )
        // The blocker only decides which actor fades, so with no actor near it is not looked for.
        guard !scene.actors.isEmpty else { return scene }
        scene.wantedEye = session.rigs.thirdPersonCamera.wantedEye(resolvedTo: eye) ?? eye
        scene.blocker = fadeBlocker(from: scene.pivot, to: scene.wantedEye)
        return scene
    }

    /// The first world surface the fade's sphere touches between the pivot and the wanted eye.
    private func fadeBlocker(
        from pivot: SIMD3<Float>, to eye: SIMD3<Float>
    ) -> ActorCameraFade.Blocker? {
        let length = simd_distance(pivot, eye)
        guard length > 0, let shapes = session.motion.collisionQuery else { return nil }
        let sweep = ShapeSweepQuery.sphere(
            center: pivot, radius: ActorCameraFade.probeRadius, direction: eye - pivot,
            maximumDistance: length
        )
        return ShapeSweeper.firstHit(query: sweep, shapes: shapes(sweep.bounds)).map {
            ActorCameraFade.Blocker(along: $0.distance / length, contact: $0.position)
        }
    }

    public var restorePose: FreeFlyCamera? {
        session.rigs.dialogueCameraState.restorePose
    }

    /// The player's own view under any dialogue, cinematic, or map camera. The loaded
    /// cells follow it, so a map camera far from the player unloads nothing.
    public var playerViewPosition: SIMD3<Float> {
        restorePose?.position ?? session.freeFlyCamera.position
    }

    /// True while a conversation owns the view.
    public var isDialogueCameraEngaged: Bool {
        session.rigs.dialogueCameraState.focus != nil
    }

    /// True while the override frames the player's own head.
    var isDialogueCameraFramingPlayer: Bool {
        session.rigs.dialogueCameraState.focus?.framesPlayer ?? false
    }

    /// The pose the last resolve settled on, or nil when none has run.
    public var dialogueCameraPose: DialogueCameraPose? {
        session.rigs.dialogueCameraState.camera.pose
    }

    /// The field of view that mode projects with, which is what releasing the
    /// override re-projects to. The one statement of the per-mode rule;
    /// `activeFOVYRadians` reads it rather than repeating it.
    var dialogueCameraRestoreFOVYRadians: Float {
        session.movementMode == .walk
            ? session.rigs.firstPersonCamera.fovYRadians
            : FirstPersonCamera.defaultFOVYRadians
    }

    /// Engages, re-aims, or releases the override: one decision about who the view
    /// frames. Engaging and releasing both re-project, because the dialogue field of
    /// view differs from first person.
    public func setDialogueCameraFocus(_ focus: DialogueCameraFocus?) {
        let wasEngaged = isDialogueCameraEngaged
        restorePlayerCameraPose()
        session.rigs.dialogueCameraState.focus = focus
        if focus == nil {
            session.rigs.dialogueCameraState.camera.reset()
        }
        applyDialogueCamera()
        guard wasEngaged != isDialogueCameraEngaged else { return }
    }

    /// The speaker's aim point, or nil when no conversation is open. The first call of a
    /// conversation sets up the turn, in first person only, toward the stored angles; later
    /// calls move only the aim the look limits use. Ending it restores nothing.
    public func setDialogueSpeakerAim(_ aim: SIMD3<Float>?) {
        let state = session.rigs.dialogueCameraState
        guard let aim else {
            session.rigs.dialogueCameraState.speakerAim = nil
            session.rigs.dialogueCameraState.turn = nil
            return
        }
        session.rigs.dialogueCameraState.speakerAim = aim
        let view = session.freeFlyCamera
        guard state.speakerAim == nil, session.movementMode == .walk else { return }
        session.rigs.dialogueCameraState.turn = DialogueTurn(
            eye: view.position, yaw: view.yaw, pitch: view.pitch, aim: aim
        )
    }

    /// The menu pointer while a conversation is open; nil stops the edge look.
    public func setDialoguePointer(_ location: SIMD2<Float>?, viewSize: SIMD2<Float>) {
        session.rigs.dialogueCameraState.pointer = location.map { ($0, viewSize) }
    }

    /// How far the turn to the speaker has come, 0 to 1, or nil when no turn runs.
    var dialogueTurnProgress: Float? {
        session.rigs.dialogueCameraState.turn.map { $0.elapsed / DialogueTurn.duration }
    }

    /// Runs the turn to the speaker, which owns the view while it lasts, then damps look
    /// input that turns away from the speaker.
    func steerDialogueTurn(_ frameInput: inout CameraInput) {
        guard
            session.movementMode.isPlayerControlled,
            let aim = session.rigs.dialogueCameraState.speakerAim
        else { return }
        if var turn = session.rigs.dialogueCameraState.turn, !turn.isDone {
            let angles = turn.advance(by: session.lastTransitionDelta)
            session.rigs.dialogueCameraState.turn = turn
            session.freeFlyCamera.yaw = angles.yaw
            session.freeFlyCamera.pitch = angles.pitch
            frameInput.lookRight = 0
            frameInput.lookUp = 0
            return
        }
        if let pointer = session.rigs.dialogueCameraState.pointer {
            let edge = DialogueTurn.edgeLook(
                pointer: pointer.location, viewSize: pointer.viewSize,
                deltaTime: session.lastTransitionDelta
            )
            frameInput.lookRight += edge.x
            frameInput.lookUp += edge.y
        }
        let offset = DialogueTurn.speakerOffset(
            yaw: session.freeFlyCamera.yaw, eye: session.freeFlyCamera.position, aim: aim
        )
        frameInput.lookRight *= DialogueTurn.lookScale(
            lookRight: frameInput.lookRight, offset: offset,
            stops: session.movementMode == .walk ? .firstPerson : .thirdPerson
        )
    }

    /// Puts the player's own pose back. Safe to call when nothing is applied,
    /// which is what lets the input frame start with it unconditionally.
    public func restorePlayerCameraPose() {
        guard let restorePose = session.rigs.dialogueCameraState.restorePose else { return }
        session.freeFlyCamera = restorePose
        session.rigs.dialogueCameraState.restorePose = nil
    }

    /// Resolves this frame's framing and writes it into the view pose.
    ///
    /// Called at the end of every input frame, and directly by
    /// `setDialogueCameraFocus` so a session that renders without running the
    /// input loop — an offscreen A/B frame, a test — is framed the same way a
    /// live one is.
    public func applyDialogueCamera() {
        restorePlayerCameraPose()
        let playerPose = session.freeFlyCamera
        let shake = session.rigs.cinematicCameraState.shakeOffset
        defer {
            if session.rigs.dialogueCameraState.restorePose != nil || shake != .zero {
                session.freeFlyCamera.position += shake
                session.rigs.dialogueCameraState.restorePose = playerPose
            }
        }
        if session.cinematicSteps.applyCinematicPose() {
            session.rigs.dialogueCameraState.restorePose = playerPose
            return
        }
        if let picture = downedPicture(over: playerPose) {
            session.rigs.dialogueCameraState.restorePose = playerPose
            session.freeFlyCamera = picture
            return
        }
        guard let focus = session.rigs.dialogueCameraState.focus else { return }
        session.rigs.dialogueCameraState.restorePose = playerPose
        if let fixed = focus.fixedPose {
            let look = fixed.lookAt - fixed.eye
            let horizontal = simd_length(SIMD2<Float>(look.x, look.y))
            session.freeFlyCamera.position = fixed.eye
            if horizontal > Float.ulpOfOne {
                session.freeFlyCamera.yaw = atan2f(look.y, look.x)
            }
            session.freeFlyCamera.pitch = FreeFlyCamera.clampPitch(atan2f(look.z, horizontal))
            return
        }
        let pose = session.rigs.dialogueCameraState.camera.resolve(
            subject: DialogueCameraSubject(
                headPosition: focus.headPosition,
                playerEyePosition: focus.viewpoint ?? playerEyePosition,
                capsule: session.walkController.capsule
            ),
            collisionQuery: session.motion.collisionQuery ?? { _ in [] }
        )
        session.freeFlyCamera.position = pose.eye
        session.freeFlyCamera.yaw = pose.yaw
        session.freeFlyCamera.pitch = pose.pitch
    }

    /// Where the player's own eye is. In third person the camera is the orbit eye,
    /// so the capsule eye is used; in fly mode the view itself is the best answer.
    public var playerEyePosition: SIMD3<Float> {
        guard session.movementMode.isPlayerControlled else {
            return session.rigs.dialogueCameraState.restorePose?.position ?? session.freeFlyCamera
                .position
        }
        return session.walkController.feetPosition
            + SIMD3<Float>(0, 0, session.walkController.capsule.eyeHeight)
    }

    /// The pivot cross, the sightline, and the speaker's facing, for the world
    /// overlay registry. Drawn from the last resolved pose, so it matches the frame.
    public func appendDialogueCameraOverlay(
        context: WorldOverlayFrameContext,
        to list: inout WorldOverlayDrawList
    ) {
        guard context.dialogueCameraOverlayEnabled, let pose = dialogueCameraPose else {
            return
        }
        let arm = ThirdPersonCamera.collisionRadius * 2
        for axis in [SIMD3<Float>(arm, 0, 0), SIMD3(0, arm, 0), SIMD3(0, 0, arm)] {
            list.addLineSegment(
                pose.target - axis,
                pose.target + axis,
                color: Self.dialogueCameraPivotColor
            )
        }
        list.addLineSegment(
            playerEyePosition,
            pose.target,
            color: Self.dialogueCameraSightlineColor
        )
        list.addLineSegment(pose.eye, pose.target, color: Self.dialogueCameraEyeColor)
    }

    /// Yellow pivot, cyan player sightline, magenta camera axis: three hues far
    /// enough apart to tell apart over any cell art.
    private static let dialogueCameraPivotColor = SIMD4<Float>(1, 0.85, 0.2, 1)
    private static let dialogueCameraSightlineColor = SIMD4<Float>(0.2, 0.9, 1, 1)
    private static let dialogueCameraEyeColor = SIMD4<Float>(1, 0.3, 0.9, 1)
}
