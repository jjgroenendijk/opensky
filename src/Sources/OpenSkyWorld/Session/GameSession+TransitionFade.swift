// The engine's fade overlay for sleep, the skills menu, the world map, and fast travel. A move
// waits under the black, as in the game (docs/skyrim/ui/fade-overlay.md).

import OpenSkyRenderCore

extension GameSession {
    /// Fades the overlay to black, then runs `action` once it is black. A later fade drops
    /// a waiting action.
    public func fadeToBlack(
        hold: Float = 0, length: Float, then action: (@MainActor () -> Void)? = nil
    ) {
        imageSpace.transitionFade.fadeOut(hold: hold, length: length)
        afterFadeToBlack = action
        runActionIfBlack()
    }

    /// Clears the overlay and closes it; a closed overlay stays closed.
    public func fadeFromBlack(hold: Float = 0, length: Float) {
        guard imageSpace.transitionFade.isOpen else { return }
        afterFadeToBlack = nil
        imageSpace.transitionFade.fadeIn(hold: hold, length: length)
    }

    public func cutToBlack() {
        afterFadeToBlack = nil
        imageSpace.transitionFade.cutToBlack()
    }

    /// A loading cover took over the black, so the engine's fade closes under it.
    public func closeTransitionFade() {
        imageSpace.transitionFade.close()
    }

    func advanceTransitionFade(_ deltaTime: Float) {
        imageSpace.transitionFade.advance(deltaTime)
        runActionIfBlack()
    }

    private func runActionIfBlack() {
        guard imageSpace.transitionFade.isBlack, let action = afterFadeToBlack else { return }
        afterFadeToBlack = nil
        action()
    }
}
