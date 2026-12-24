// The HUD sends the sneak eye to the movie when it changes.

extension HUDCoordinator {
    /// `eye` is how open it is, 0 to 100, or nil while it does not show.
    public func updateSneakEye(_ eye: Int?) {
        guard eye != shownSneakEye else { return }
        let last = shownSneakEye
        shownSneakEye = eye
        callMovie { HUDMovieBridge.setSneakEye(eye, after: last, runtime: $0) }
    }
}
