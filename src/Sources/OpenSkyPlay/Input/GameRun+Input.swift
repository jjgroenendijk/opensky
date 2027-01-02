// The player's input, from any device, on its way into the running game. Before the
// session exists every call does nothing.

import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkyScriptingInterface

extension GameRun {
    /// The path every world and menu action takes, shared with the agent control server.
    public var dispatcher: GameInputDispatcher {
        session?.dispatcher ?? GameInputDispatcher(input: cameraInput, menuMode: menuMode)
    }

    /// The input event name of a world key, such as "Jump", for help messages.
    public func noteInputEvent(_ event: String) {
        session?.messages.noteInputEvent(event)
    }

    /// The Controls page waiting for a key; true when it took the key.
    public func captureKey(scanCode: UInt32) -> Bool {
        session?.systemMenu.captureKey(scanCode: scanCode) ?? false
    }

    /// Wheel steps, positive away from the player: a menu's list, zoom, or item, and
    /// outside a menu the third-person zoom.
    public func scroll(steps: Float) {
        guard menuMode.isMenuMode else {
            cameraInput.addZoom(steps: steps)
            return
        }
        guard let session else { return }
        session.mapMenu.zoom(steps: steps, gamepad: false)
        session.inventoryMenu.scroll(steps: steps)
        ContainerMenuMouse(owner: session.containerMenu).scroll(steps: steps)
        session.menuScreens.scroll(steps: steps)
    }

    /// The button that turns the world map went down or up.
    public func holdMapTurn(_ held: Bool) {
        session?.mapMenu.holdTurn(held)
    }

    /// The Backspace key went down in a menu, or up.
    public func holdErase(_ held: Bool) {
        session?.raceMenu.holdErase(held)
    }

    /// A letter key in a menu that no control is bound to, such as Y for "Yes".
    public func press(letter: Character) {
        _ = session?.messages.press(letter: letter)
    }

    /// A menu that takes typed text, such as the race menu name; true when it did.
    @discardableResult
    public func type(_ text: String) -> Bool {
        guard let session else { return false }
        return session.raceMenu.type(text) || session.menuScreens.textEntry.type(text)
    }
}
