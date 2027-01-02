// Renderer camera movement split from Renderer.swift for file-length limits.

import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd

extension GameSession.MovementSteps {
    /// Seeds the walk controller from the camera pose during `init`, before every
    /// stored property is set, which is why it is a static factory rather than a method.
    public static func makeMovement(
        _ camera: FreeFlyCamera,
        _ configuration: PlayerMovementConfiguration
    ) -> (WalkController, LocomotionBridge) {
        (
            WalkController(cameraPosition: camera.position, configuration: configuration),
            LocomotionBridge(configuration: configuration)
        )
    }

    public func reseedMovement(camera newCamera: SceneCamera) {
        session.playerPlacements += 1
        session.loadPlacements += session.isPlacedByLoad ? 1 : 0
        // A held dialogue pose describes a place the player is no longer in,
        // and restoring it after the reseed would undo the teleport.
        session.dialogueCameraSteps.restorePlayerCameraPose()
        session.rigs.dialogueCameraState.camera.reset()
        session.freeFlyCamera = FreeFlyCamera(framing: newCamera)
        // Fly mode looks from eye height too, so a later switch to walk puts the feet
        // on the spot rather than an eye height below its floor.
        if let feet = newCamera.walkFeetPosition {
            session.freeFlyCamera.position = feet
                + SIMD3<Float>(0, 0, session.walkController.capsule.eyeHeight)
        }
        session.walkController.reset(cameraPosition: session.freeFlyCamera.position)
        session.motion.eyeSpring.reset()
        session.motion.rideView.forget()
        session.motion.ownCamera = nil
        // A reseed is a teleport: the bridge's edge state describes a place the
        // player is no longer in, so it must not raise a landing or a swim exit
        // on the next step.
        session.locomotion.reset(feet: session.walkController.feetPosition)
        session.rigs.thirdPersonCamera.reset()
    }

    /// Puts the player's feet at `feet` and keeps the view, as a vehicle seat does.
    /// Third person keeps its orbit around the new feet.
    public func placePlayerFeet(at feet: SIMD3<Float>) {
        guard session.movementMode.isPlayerControlled else { return }
        let eye = feet + SIMD3<Float>(0, 0, session.walkController.capsule.eyeHeight)
        session.walkController.reset(cameraPosition: eye)
        session.freeFlyCamera.position = session.movementMode == .thirdPerson
            ? session.rigs.thirdPersonCamera.resolve(
                pivot: session.motion.playerMount?.viewPivot
                    ?? session.rigs.thirdPersonPivot(feet: feet),
                yaw: session.freeFlyCamera.yaw,
                pitch: session.freeFlyCamera.pitch,
                framing: session.motion.thirdPersonViewOffset,
                distance: session.motion.thirdPersonDistance(pitch: session.freeFlyCamera.pitch),
                collisionQuery: session.motion.collisionQuery ?? { _ in [] }
            )
            : eye
    }

    /// Puts the body's root on a seat and the feet below the seat idle's `head` bone, given
    /// in the root's space. The seat holds without a head bone too: a walking step there
    /// would drop the player out of the seat state. The first-person eye follows the seat.
    public func seatPlayer(at root: float4x4, head: SIMD3<Float>?) {
        defer { session.rigSteps.followSeat() }
        session.motion.playerSeat = root
        session.motion.seatedHead = head.map { $0 * session.rigs.firstPersonScale }
            ?? session.motion.seatedHead
        guard let head = session.motion.seatedHead else {
            let origin = root.columns.3
            placePlayerFeet(at: SIMD3(origin.x, origin.y, origin.z))
            return
        }
        let eye = root * SIMD4(head, 1)
        placePlayerFeet(at: SIMD3(eye.x, eye.y, eye.z - session.walkController.capsule.eyeHeight))
    }

    /// Steps the camera and the transition clock, and returns the camera's time step.
    private func advanceClocks() -> Float {
        // Menu mode pauses the sim: dt goes to zero so the camera holds its pose
        // while the clock keeps its mark fresh (resume carries no time jump).
        let dt = session.cameraClock.advance(
            to: session.renderer.wallClock.now,
            paused: session.worldSimPaused
        )
            * session.playerTimeScale * session.bowZoomTimeScale
            * session.rigs.downedView.timeScale
        session.lastCameraDelta = min(max(dt, 0), WalkController.maximumFrameTime)
        session.lastTransitionDelta = session.transitionClock.advance(
            to: session.renderer.wallClock.now, paused: false
        )
        return dt
    }

    /// Advances active movement mode by one input frame. First frame makes no
    /// move. dt clamps to 100 ms; WalkController further uses fixed substeps.
    public func advanceCamera() {
        guard let input = session.input else { return }
        // The dialogue camera stands in for the player's view between frames
        // (RendererDialogueCamera.swift). Everything below simulates the
        // player, and simulating against a pose that is looking at somebody
        // else would turn the player to face them, so the player's own pose
        // goes back first and the override is re-applied at the end.
        session.dialogueCameraSteps.restorePlayerCameraPose()
        beginRideFrame()
        let dt = advanceClocks()
        if session.worldSimPaused, session.menuAnimatesPlayer() {
            session.locomotion.advanceInPausedMenu(
                deltaTime: min(session.lastTransitionDelta, WalkController.maximumFrameTime)
            )
        }
        if session.weatherSteps.fadeHoldsPlayerInput {
            input.releaseAll()
        }
        input.isSneakKeyIdle = session.movementMode.isPlayerControlled
            && session.locomotion.status.gait == .sprint
        var frameInput = input.makeInput(dt: dt)
        // A view narrower than the default turns up and down slower.
        if session.movementMode.isPlayerControlled {
            frameInput.lookUp *= min(1, FieldOfView.factor(vertical: session.viewFOVYRadians))
        }
        session.rigs.downedView.advance(by: session.lastTransitionDelta)
        holdPlayer(&frameInput)
        steerPlayerWalk(&frameInput)
        session.dialogueCameraSteps.steerDialogueTurn(&frameInput)
        advancePointOfView(&frameInput)
        session.motion.riderLookPitchRange = nil
        session.rigs.thirdPersonCamera.advance(dt: session.lastCameraDelta)
        session.motion.advanceFraming(
            events: session.locomotion.drainCameraEvents(),
            rightHandType: session.locomotion.actorState.rightHandType,
            isThirdPerson: session.movementMode == .thirdPerson, dt: session.lastCameraDelta
        )
        switch session.movementMode {
        case .fly:
            session.freeFlyCamera.update(frameInput)
        case .walk where session.motion.playerMount?.isMountActive == true,
             .thirdPerson where session.motion.playerMount?.isMountActive == true:
            advanceMounted(frameInput)
        case .walk where session.motion.playerSeat != nil,
             .thirdPerson where session.motion.playerSeat != nil:
            session.motion.freeTurn.end(in: &session.freeFlyCamera)
            // The vehicle or the furniture places a seated player; only the view turns.
            advanceSeatedLook(frameInput)
            session.locomotion.advanceSeated(
                deltaTime: session.lastCameraDelta, feet: session.walkController.feetPosition
            )
            if frameInput.moveForward != 0 || frameInput.moveRight != 0 || frameInput.jump {
                session.motion.playerFurniture?.playerAskedToStand()
            }
        case .walk, .thirdPerson:
            advancePlayer(frameInput)
        }
        advanceRideBlend()
        session.rigSteps.updatePlayerBodyPose()
        session.rigSteps.placeFirstPersonEye()
        session.rigSteps.updatePlayerFirstPersonPose()
        showPicture()
        session.dialogueCameraSteps.applyDialogueCamera()
    }

    /// A paralysed player does nothing. One that a package or the end of a ride moves only stands.
    private func holdPlayer(_ frameInput: inout CameraInput) {
        guard session.movementMode.isPlayerControlled else { return }
        if session.rigs.downedView.isDown {
            frameInput.lookRight = 0
            frameInput.lookUp = 0
            frameInput.zoomSteps = 0
        }
        if session.motion.isPlayerParalysed {
            frameInput = frameInput.holdingStill
        }
        if session.motion.isPlayerAIDriven?() == true || session.motion.isRideViewBlending {
            frameInput = frameInput.standingStill
        }
    }

    /// Switches camera mode, re-seating the capsule under the current eye when
    /// the new mode simulates a player. Shared by the camera key and the
    /// camera selector so the two cannot drift apart.
    public func setMovementMode(_ wanted: CameraMovementMode) {
        // A horse has no first person (docs/skyrim/world/riding.md#the-camera-on-a-horse).
        let mode = wanted == .walk && session.motion.rideView.kind == .horse
            ? .thirdPerson : wanted
        if session.motion.playerMount?.isMountActive != true {
            session.motion.rideView.forget()
        }
        guard mode != session.movementMode else { return }
        // Re-seating the capsule reads the view pose, which a live conversation
        // is standing in for; the mode change happens to the player's own pose
        // and the override goes back on top of the result.
        session.dialogueCameraSteps.restorePlayerCameraPose()
        defer { session.dialogueCameraSteps.applyDialogueCamera() }
        takeOwnCamera()
        session.motion.freeTurn = FreeTurn()
        let wasPlayerControlled = session.movementMode.isPlayerControlled
        session.movementMode = mode
        session.rigs.thirdPersonCamera.reset()
        // The field of view is per mode, so the projection follows the mode now.
        guard mode.isPlayerControlled else { return }
        // Coming from fly, the eye is wherever the developer left it and the
        // capsule has to be placed under it. Switching between the two player
        // modes must not move the capsule at all: the body is already standing
        // somewhere, and re-seating it would teleport the player by the orbit
        // distance every time the camera key is pressed.
        guard !wasPlayerControlled else { return }
        session.walkController.reset(cameraPosition: session.freeFlyCamera.position)
        settlePlayerOnGround()
        session.locomotion.reset(feet: session.walkController.feetPosition)
    }

    /// Stands the player's feet on the ground under them, as `coc` does, so a placement
    /// from any height does not end in a fall. False while nothing under the spot is loaded.
    @discardableResult
    public func settlePlayerOnGround() -> Bool {
        guard
            session.movementMode.isPlayerControlled, session.motion.playerSeat == nil,
            session.motion.playerMount?.isMountActive != true
        else { return false }
        var probe = session.walkController
        guard probe.standOnGround(
            sampleGround: session.motion.terrainSampler ?? { _ in nil },
            query: session.motion.collisionQuery ?? { _ in [] },
            water: { session.locomotion.sampleWater?($0) }
        ) else { return false }
        placePlayerFeet(at: probe.feetPosition)
        return true
    }

    /// Turns the view to the package walk's next waypoint and holds forward, until
    /// the last one is reached.
    private func steerPlayerWalk(_ frameInput: inout CameraInput) {
        guard
            !session.motion.playerWalkPath.isEmpty,
            session.movementMode.isPlayerControlled else { return }
        let feet = session.walkController.feetPosition
        let remaining = PlayerPackageWalk.remainingPath(session.motion.playerWalkPath, feet: feet)
        session.motion.playerWalkPath = remaining
        guard
            let next = remaining.first,
            let yaw = PlayerPackageWalk.steeringYaw(feet: feet, target: next)
        else {
            session.motion.onPlayerWalkArrived?()
            return
        }
        session.motion.freeTurn = FreeTurn()
        session.freeFlyCamera.yaw = yaw
        frameInput.moveForward = 1
        frameInput.moveRight = 0
        frameInput.lookRight = 0
    }

    /// A cart seat turns the seated look's offset and pitch, which `placeFirstPersonEye`
    /// puts on the eye node; any other seat turns the free view.
    private func advanceSeatedLook(_ frameInput: CameraInput) {
        guard session.movementMode == .walk, let rules = session.motion.seatedLookRules?() else {
            session.freeFlyCamera.applyLook(
                lookRight: frameInput.lookRight, lookUp: frameInput.lookUp
            )
            if let limit = session.motion.playerMount?.sittingMaximumLookDown {
                session.freeFlyCamera.pitch = max(session.freeFlyCamera.pitch, -limit)
            }
            return
        }
        session.motion.seatedLook.advance(
            look: SIMD2(-frameInput.lookRight, frameInput.lookUp) * FreeFlyCamera.lookSensitivity,
            rules: rules,
            dt: session.lastCameraDelta
        )
    }

    /// The Toggle POV key and the wheel switch first and third person and zoom the third
    /// person camera. The developer's fly camera leaves for first person on the key. The
    /// camera of a mount only zooms.
    private func advancePointOfView(_ frameInput: inout CameraInput) {
        guard session.movementMode.isPlayerControlled else {
            if frameInput.pointOfViewPressed {
                setMovementMode(.walk)
            }
            return
        }
        guard session.motion.rideView.kind == nil else {
            advanceRideZoom(&frameInput)
            return
        }
        guard !session.motion.isRideViewBlending else { return }
        let view: PointOfViewToggle.View = session.movementMode == .thirdPerson
            ? .thirdPerson : .firstPerson
        var toggle = session.motion.pointOfView
        var changes: [PointOfViewToggle.Change] = []
        let isLocked = session.rigs.isViewLocked
        if isLocked {
            toggle.letGo()
        } else if frameInput.pointOfViewPressed {
            toggle.press(in: view)
        }
        changes.append(toggle.wheel(steps: frameInput.zoomSteps, in: view))
        let standingStill = standsStill(frameInput)
        let step = toggle.advance(
            in: view, look: frameInput.gameLook, standingStill: standingStill, dt: frameInput.dt
        )
        changes.append(step.change)
        if frameInput.pointOfViewReleased {
            changes.append(toggle.release(in: view))
        }
        session.motion.pointOfView = toggle
        for change in changes where !isLocked {
            switch change {
            case .toThirdPerson: setMovementMode(.thirdPerson)
            case .toFirstPerson: setMovementMode(.walk)
            case .none: break
            }
        }
    }

    /// One input frame on a mount: the view turns, the mount moves, and the rider's
    /// graph follows. The vehicle pass places the rider on the saddle.
    private func advanceMounted(_ frameInput: CameraInput) {
        session.freeFlyCamera.applyLook(lookRight: frameInput.lookRight, lookUp: frameInput.lookUp)
        let range = session.motion.playerMount?.lookPitchRange(
            weaponOut: session.locomotion.actorState.weaponDrawn
        )
        session.motion.riderLookPitchRange = range
        if let range {
            session.freeFlyCamera.pitch = min(
                max(session.freeFlyCamera.pitch, range.lowerBound),
                range.upperBound
            )
        }
        session.locomotion.actorState.setCamera(
            position: session.freeFlyCamera.position,
            forward: session.freeFlyCamera.forward,
            pitch: session.freeFlyCamera.pitch
        )
        let rider = MountRules.riderInput(
            frameInput, rightHandType: session.locomotion.actorState.rightHandType,
            kind: session.motion.playerMount?.mountKind ?? .horse
        )
        session.locomotion.acceptFrame(rider)
        var world = MountStepWorld(
            sampleGround: session.motion.terrainSampler ?? { _ in nil },
            collisionQuery: session.motion.collisionQuery ?? { _ in [] }
        )
        world.heldPlace = heldPlace
        world.sampleWater = { session.locomotion.sampleWater?($0) }
        let step = session.motion.playerMount?.advanceMount(
            input: frameInput, cameraYaw: session.freeFlyCamera.yaw,
            weaponDrawn: session.locomotion.actorState.weaponDrawn, world: world
        )
        if let step {
            session.freeFlyCamera.yaw = session.motion.rideView.turn(
                yaw: session.freeFlyCamera.yaw, heading: step.yaw, speed: step.motion.speed
            )
        }
        session.locomotion.advanceRiding(
            deltaTime: session.lastCameraDelta, feet: session.walkController.feetPosition,
            yaw: step?.yaw ?? session.freeFlyCamera.yaw, mount: step?.motion ?? .still
        )
    }

    /// Gives the walk controller the shape of the player's body, when a new body or a race
    /// change made another one.
    private func resizePlayer() {
        guard let assembly = session.rigs.playerBody?.assembly else { return }
        let shape = ActorBodyShape(
            halfExtents: assembly.bodySize.map { $0 / 2 },
            sizing: session.motion.playerBodySizing?() ?? .person, scale: session.rigs.playerScale
        )
        guard shape != session.motion.playerShape else { return }
        session.motion.playerShape = shape
        session.walkController.resize(to: shape, from: session.locomotion.configuration)
    }

    /// Where a border region puts the player or its mount back after this frame's move. An
    /// interior has coordinates of its own and no border.
    private func heldPlace(feet: SIMD3<Float>, isSupported: Bool) -> SIMD3<Float>? {
        guard
            session.sky.imageSpaceLinks?.interior == nil,
            let check = session.motion.border?.check(
                feet: feet, isSupported: isSupported, dt: session.lastCameraDelta
            )
        else { return nil }
        if check.showsNotice {
            session.motion.onBorderReached?()
        }
        return check.place
    }

    /// One input frame of simulated player movement, shared by `.walk` and
    /// `.thirdPerson`: the same capsule, the same locomotion bridge, and the
    /// same behavior graph. Only where the eye ends up differs.
    private func advancePlayer(_ wanted: CameraInput) {
        var frameInput = turnFreely(wanted)
        session.locomotion.actorState.setCamera(
            position: session.freeFlyCamera.position,
            forward: session.freeFlyCamera.forward,
            pitch: session.freeFlyCamera.pitch
        )
        session.locomotion.acceptFrame(frameInput)
        session.locomotion.movement = session.motion.playerMovement?() ?? ActorMovementSpeeds()
        session.locomotion.movement.multiplier *= session.rigs.playerScale
        session.locomotion.actorScale = session.rigs.playerScale
        session.locomotion.isThirdPerson = session.movementMode == .thirdPerson
        if session.locomotion.viewDrive.dropsOtherTurns {
            frameInput.lookRight = 0
        }
        resizePlayer()
        session.walkController.carryVelocity = session.motion.characterCarry?(
            session.walkController.capsule, session.walkController.feetPosition
        ) ?? .zero
        let feetBefore = session.walkController.feetPosition
        let worldQuery = session.motion.collisionQuery ?? { _ in [] }
        let bodies = session.motion.characterBodies?(feetBefore) ?? []
        session.walkController.update(
            camera: &session.freeFlyCamera,
            input: frameInput,
            sampleGround: session.motion.terrainSampler ?? { _ in nil },
            collisionQuery: { bounds in
                worldQuery(bounds) + bodies.filter { $0.bounds.overlaps(bounds) }
            },
            plan: { [locomotion = session.locomotion] state in locomotion.plan(state) }
        )
        applyMagnetism(frameInput, feetBefore: feetBefore)
        let feet = session.walkController.feetPosition
        session.walkController.raiseToLand(session.motion.landHeight?(SIMD2(feet.x, feet.y)))
        let controller = session.walkController
        if let place = heldPlace(
            feet: controller.feetPosition, isSupported: controller.isGrounded
        ) {
            session.walkController.putBack(to: place)
        }
        // The view follows the drawn capsule, blended between steps.
        session.freeFlyCamera.position = session.walkController.drawnCameraPosition
        guard session.movementMode == .thirdPerson else { return }
        placeThirdPersonEye()
    }

    /// Third person pulls the eye back out to the orbit position, so the look angles
    /// `WalkController.update` integrated are the ones used here.
    func placeThirdPersonEye() {
        let view = session.motion.freeTurn.turned(session.freeFlyCamera)
        session.freeFlyCamera.position = session.rigs.thirdPersonCamera.resolve(
            pivot: session.rigs.thirdPersonPivot(
                feet: session.walkController.drawnFeetPosition
            ),
            yaw: view.yaw,
            pitch: view.pitch,
            framing: session.motion.thirdPersonViewOffset,
            distance: session.motion.thirdPersonDistance(pitch: view.pitch),
            collisionQuery: session.motion.collisionQuery ?? { _ in [] }
        )
    }

    /// Melee magnetism: slows the view on the object under the crosshair.
    private func applyMagnetism(_ input: CameraInput, feetBefore: SIMD3<Float>) {
        let delta = session.lastCameraDelta
        guard session.motion.magnetism.isEnabled, delta > 0 else { return }
        let feet = session.walkController.feetPosition
        var frame = MeleeMagnetism.Frame()
        frame.speed = simd_length(SIMD2(feet.x - feetBefore.x, feet.y - feetBefore.y)) / delta
        frame.strafe = input.moveRight
        frame.heading = session.freeFlyCamera.yaw
        frame.look = SIMD2(-input.lookRight, input.lookUp) * FreeFlyCamera.lookSensitivity
        frame.turnSpeed = session.locomotion.rotateInPlaceSpeed ?? frame.turnSpeed
        frame.weaponDrawn = session.locomotion.actorState.weaponDrawn
        frame.deltaTime = delta
        let ray = PlayerViewRay.make(
            mode: session.movementMode, camera: session.freeFlyCamera,
            pivot: session.walkController.cameraPosition,
            framing: session.motion.thirdPersonOffset
        )
        let sighting = ray.flatMap { session.motion.magnetismSighting?($0) }
        let change = session.motion.magnetism.step(frame, sighting: sighting, feet: feet)
        session.freeFlyCamera.yaw += change.heading
        session.freeFlyCamera.pitch = FreeFlyCamera.clampPitch(
            session.freeFlyCamera.pitch + change.pitch
        )
    }
}
