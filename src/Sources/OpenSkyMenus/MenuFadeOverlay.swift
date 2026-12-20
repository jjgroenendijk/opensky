// The engine's black fade overlay, which the skills menu and the map open
// (docs/skyrim/ui/fade-overlay.md).

/// The defaults have no overlay: a fade to black runs its action at once.
public protocol MenuFadeOverlay: AnyObject {
    /// Fades to black over `length` seconds from the current cover, then runs `action`.
    func fadeOverlayToBlack(length: Float, then action: (@MainActor () -> Void)?)
    /// Holds for `hold` seconds, clears over `length`, and closes the overlay.
    func fadeOverlayFromBlack(hold: Float, length: Float)
    func cutFadeOverlayToBlack()
}

extension MenuFadeOverlay {
    public func fadeOverlayToBlack(length _: Float, then action: (@MainActor () -> Void)?) {
        action?()
    }

    public func fadeOverlayFromBlack(hold _: Float, length _: Float) {}

    public func cutFadeOverlayToBlack() {}
}
