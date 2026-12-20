// The skills menu and the map open the session's fade overlay
// (docs/skyrim/ui/fade-overlay.md). Without a session there is nothing to fade.

import OpenSkyMenus
import OpenSkySessionInterface

/// The fade overlay of a session; nil runs a fade to black's action at once.
struct SessionFadeOverlay {
    let session: (any GameSessionPort)?

    func toBlack(length: Float, then action: (@MainActor () -> Void)?) {
        guard let session else {
            action?()
            return
        }
        session.fadeToBlack(hold: 0, length: length, then: action)
    }

    func fromBlack(hold: Float, length: Float) {
        session?.fadeFromBlack(hold: hold, length: length)
    }

    func cutToBlack() {
        session?.cutToBlack()
    }
}

extension MapWorldAdapter {
    public func fadeOverlayToBlack(length: Float, then action: (@MainActor () -> Void)?) {
        SessionFadeOverlay(session: game.gameSession).toBlack(length: length, then: action)
    }

    public func fadeOverlayFromBlack(hold: Float, length: Float) {
        SessionFadeOverlay(session: game.gameSession).fromBlack(hold: hold, length: length)
    }

    public func cutFadeOverlayToBlack() {
        SessionFadeOverlay(session: game.gameSession).cutToBlack()
    }
}

extension MenuWorldSkillsRaceAdapter {
    public func fadeOverlayToBlack(length: Float, then action: (@MainActor () -> Void)?) {
        SessionFadeOverlay(session: game.gameSession).toBlack(length: length, then: action)
    }

    public func fadeOverlayFromBlack(hold: Float, length: Float) {
        SessionFadeOverlay(session: game.gameSession).fromBlack(hold: hold, length: length)
    }

    public func cutFadeOverlayToBlack() {
        SessionFadeOverlay(session: game.gameSession).cutToBlack()
    }
}
