// The HUD sends the sneak eye and its red look to the movie when they change.

extension HUDCoordinator {
    /// `eye` is how open it is, 0 to 100, or nil while it does not show.
    public func updateSneakEye(_ eye: Int?) {
        guard eye != shownSneakEye else { return }
        let last = shownSneakEye
        shownSneakEye = eye
        callMovie { HUDMovieBridge.setSneakEye(eye, after: last, runtime: $0) }
    }

    /// The red look, while the player casts at a place that does not take the spell.
    public func updateAlert(_ isAlert: Bool) {
        guard isAlert != shownAlert else { return }
        shownAlert = isAlert
        callMovie { HUDMovieBridge.setAlert(isAlert, runtime: $0) }
    }
}
