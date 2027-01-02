// The session's side of a rider's view: it starts with the ride, zooms by itself, and gives
// the old view back (docs/skyrim/world/riding.md#the-camera-on-a-horse).

import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface

extension GameSession.MovementSteps {
    /// The player's own camera goes back in the place of a blended picture, and a ride that
    /// began since the last frame takes the view.
    func beginRideFrame() {
        takeOwnCamera()
        session.motion.rideView.note(picture: session.freeFlyCamera)
        followRide()
    }

    /// Starts and ends the mount camera with the ride.
    func followRide() {
        let mount = session.motion.playerMount
        let kind = mount?.isMountActive == true ? mount?.mountKind : nil
        switch (session.motion.rideView.kind, kind) {
        case let (nil, kind?): startRideView(on: kind)
        case (_?, nil):
            let turnsFreely = session.movementMode == .thirdPerson
                && session.motion.rideView.staysInThirdPerson
            session.motion.rideView.end(in: session.movementMode)
            if turnsFreely {
                session.motion.freeTurn = .afterRide
                placeThirdPersonEye()
            }
        default: break
        }
    }

    private func startRideView(on kind: MountKind) {
        guard session.movementMode.isPlayerControlled else { return }
        let heading = session.motion.playerMount?.mountHeading ?? session.freeFlyCamera.yaw
        let view = session.movementMode
        setMovementMode(.thirdPerson)
        session.motion.freeTurn = FreeTurn()
        session.rigs.thirdPersonCamera.reset()
        session.motion.rideView.begin(on: kind, heading: heading, from: view)
        session.motion.framing.beginRide(offset: session.motion.playerMount?.cameraOffset)
        session.freeFlyCamera.yaw = heading
        session.freeFlyCamera.roll = 0
    }

    /// The key and the wheel zoom the mount's camera and never change to first person.
    func advanceRideZoom(_ frameInput: inout CameraInput) {
        guard session.movementMode == .thirdPerson, var toggle = session.motion.rideView.zoom
        else { return }
        if frameInput.pointOfViewPressed {
            toggle.press(in: .thirdPerson)
        }
        _ = toggle.wheel(steps: frameInput.zoomSteps, in: .thirdPerson)
        let standingStill = frameInput.moveForward == 0 && frameInput.moveRight == 0
            && session.motion.rideView.speed == 0
        let step = toggle.advance(
            in: .thirdPerson, look: frameInput.gameLook, standingStill: standingStill,
            dt: frameInput.dt
        )
        if toggle.isHeld, standingStill {
            frameInput.lookUp = 0
            frameInput.lookRight = step.orbit / FreeFlyCamera.lookSensitivity
        }
        if frameInput.pointOfViewReleased {
            toggle.letGo()
        }
        session.motion.rideView.zoom = toggle
    }

    /// Ends the ride's view with the ride, and changes to the old view once the blend is over.
    func advanceRideBlend() {
        followRide()
        guard let view = session.motion.rideView.advance(dt: session.lastCameraDelta) else {
            return
        }
        setMovementMode(view)
        if view == .walk {
            session.freeFlyCamera.position = session.walkController.drawnCameraPosition
        }
    }

    /// Draws the free turn and the blend after a ride; the player's own camera waits behind
    /// the picture until the next frame.
    func showPicture() {
        let own = session.freeFlyCamera
        let live = session.motion.freeTurn.turned(own)
        let blend = session.motion.rideView.picture(
            live: live, eye: session.walkController.drawnCameraPosition
        )
        guard blend != nil || !session.motion.freeTurn.isZero else { return }
        session.motion.ownCamera = own
        session.freeFlyCamera = blend ?? live
    }

    /// The player's own camera goes back in the place of the drawn picture.
    func takeOwnCamera() {
        guard let own = session.motion.ownCamera else { return }
        session.freeFlyCamera = own
        session.motion.ownCamera = nil
    }

    /// Whether the player neither moves now nor wants to.
    func standsStill(_ input: CameraInput) -> Bool {
        input.moveForward == 0 && input.moveRight == 0
            && session.locomotion.status.lastPlan.horizontalDisplacement == .zero
    }

    /// Turns the third-person camera around a player at rest, and takes the look for it.
    func turnFreely(_ input: CameraInput) -> CameraInput {
        guard session.movementMode == .thirdPerson else { return input }
        let isStill = standsStill(input)
        let conditions = FreeTurn.Conditions(
            isAtRest: isStill && !session.locomotion.actorState.weaponDrawn && !session.locomotion
                .isShouting,
            isKeyHeld: isStill && session.motion.isPointOfViewHeld
        )
        let takesLook = session.motion.freeTurn.advance(
            conditions, look: input.gameLook, dt: input.dt, own: &session.freeFlyCamera
        )
        guard takesLook else { return input }
        var rest = input
        rest.lookRight = 0
        rest.lookUp = 0
        return rest
    }
}
