// The player while the race menu is open: a standing pose, a slow head look, and the head
// turned by the mouse or the stick (docs/skyrim/ui/race-menu.md).

import OpenSkyActorsInterface
import OpenSkyMenusInterface
import simd

extension RaceMenuCoordinator {
    static let standingPoseEvent = "OffsetBoundStandingPlayerInstant"
    static let lookGainVariable = "LookAtOnGain"
    static let lookGain: Float = 0.06

    /// Shows an identity on the player. A race or sex change reloads the model, so the
    /// pose and the look gain are set again, as the game does after each reload.
    func show(_ identity: PlayerIdentityState, after previous: PlayerIdentityState) {
        world?.applyPlayerIdentity(identity)
        if (identity.race, identity.isFemale) != (previous.race, previous.isFemale) {
            modelReloads += 1
            posePlayer()
        }
    }

    /// After a reload the stored gain is already 0.06, so closing leaves 0.06, as in the game.
    func posePlayer() {
        guard let world else { return }
        world.raisePlayerGraphEvent(Self.standingPoseEvent)
        if let gain = world.playerGraphReal(named: Self.lookGainVariable) {
            storedLookGain = gain
        }
        world.setPlayerGraphReal(Self.lookGain, named: Self.lookGainVariable)
        world.setPlayerHeadLook(headLook)
    }

    func releasePlayer() {
        if let storedLookGain {
            world?.setPlayerGraphReal(storedLookGain, named: Self.lookGainVariable)
        }
        storedLookGain = nil
        headLook = nil
        world?.setPlayerHeadLook(nil)
    }

    func lookPointer(_ event: MenuPointerEvent) {
        guard var look = headLook else { return }
        switch event.phase {
        case .pressed:
            look.press(atFraction: event.viewSize.x > 0 ? event.location.x / event.viewSize.x : 0)
        case .released:
            look.release()
        case .moved:
            return
        }
        headLook = look
    }

    /// The right stick this frame; positive y is up.
    public func lookStick(_ stick: SIMD2<Float>) {
        guard var look = headLook else { return }
        let before = look.value
        look.stick(stick)
        headLook = look
        if look.value != before {
            world?.setPlayerHeadLook(look)
        }
    }
}
