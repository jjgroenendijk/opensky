// MTKView subclass that turns AppKit key and pointer events into game actions
// through `GameInputDispatcher`. Click captures the pointer; Esc or focus loss releases it.
// Camera math lives in `FreeFlyCamera` (docs/opensky/camera/free-fly-camera.md).

import AppKit
import MetalKit
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import OpenSkyScriptingInterface

final class GameMetalView: MTKView {
    /// Shared with the renderer; nil before wiring (renderer then stays on its
    /// seeded pose).
    var input: CameraInputState?

    /// Menu-mode source of truth. When it reports menu mode, this
    /// view stops feeding world input and forwards the mapped menu events
    /// instead. nil (before wiring / tests) leaves every event on the world
    /// path, exactly as before menu mode existed.
    var menuMode: MenuModeController?

    /// World-mode journal key. Nil leaves J unmapped.
    var onJournalKey: (() -> Void)?

    /// The input event name of a world key, such as "Jump", for help messages.
    var onInputEvent: ((String) -> Void)?

    var pointerCapture = PointerCapture.system

    private var captured = false
    private var freedForMenu = false
    /// The right button turns the open world map.
    private var turnsMap = false

    /// World-mode inventory key. Nil leaves it unmapped.
    var onInventoryKey: (() -> Void)?

    /// The install's keys plus the player's remaps; the settings coordinator sets it.
    var bindings = InputBindings()
    /// Map, quicksave, quickload, and pause.
    var onCommand: ((GameInputAction) -> Void)?
    /// What scripts and a beast form lock now.
    var controlLocks: (() -> PlayerControlLocks)?
    /// A locked control was pressed.
    var onControlRefused: ((PlayerControlRefusal) -> Void)?
    /// The Controls page waiting for a key; true when it took the key.
    var onCapturedKey: ((UInt32) -> Bool)?
    /// A menu that takes typed text, such as the race menu name; true when it did.
    var onTypedText: ((String) -> Bool)?
    /// A letter key in a menu that no control is bound to, such as Y for "Yes".
    var onMenuLetter: ((Character) -> Void)?
    /// The Backspace key went down in a menu, or up.
    var onEraseHeld: ((Bool) -> Void)?
    /// The console key; true when the developer console took it.
    var onConsoleKey: (() -> Bool)?
    /// Mouse wheel steps in a menu, positive away from the player.
    var onMenuScroll: ((Float) -> Void)?
    /// The button that turns the world map went down or up.
    var onMapTurnHeld: ((Bool) -> Void)?
    /// The wheel outside a menu: the third-person zoom.
    var onGameScroll: ((Float) -> Void)?

    /// The path every key press takes, shared with the agent control server.
    var dispatcher: GameInputDispatcher {
        GameInputDispatcher(
            input: input,
            menuMode: menuMode,
            openJournal: onJournalKey,
            openInventory: onInventoryKey,
            onCommand: onCommand,
            locks: controlLocks?() ?? .none,
            onRefused: onControlRefused
        )
    }

    /// US ANSI virtual key codes (Carbon `kVK_*`). Physical layout, not
    /// characters, so the keys stay in place on any keyboard layout.
    private enum KeyCode {
        static let escape: UInt16 = 53
        static let erase: UInt16 = 51
        static let textKeysExcluded: Set<UInt16> = [36, 76, 53]
        /// The control map's `Console` event, scan code 0x29: the key left of 1.
        static let console = DirectInputKeyCodes.macKeyCode(0x29) ?? 50
    }

    private var inMenu: Bool {
        menuMode?.isMenuMode == true
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A menu highlights the row under a free cursor, so motion arrives uncaptured too.
        unsafe window?.acceptsMouseMovedEvents = true
        unsafe window?.makeFirstResponder(self)
        minimiseWatcher.watch(unsafe window) { [weak self] draws in
            (self?.delegate as? Renderer)?.drawsToWindow = draws
        }
    }

    private let minimiseWatcher = WindowMinimiseWatcher()

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Ignore autorepeat: the pressed-key set already holds the key, and a
        // repeat carries no new state. A locked Activate's repeat still tries its message.
        if event.isARepeat {
            applyRepeat(event)
            return
        }
        if event.keyCode == KeyCode.console, onConsoleKey?() == true {
            return
        }
        if inMenu, takeMenuKey(event) {
            return
        }
        // Outside a menu, the first Esc releases a captured pointer.
        if event.keyCode == KeyCode.escape, !inMenu, captured {
            releaseCapture()
            return
        }
        guard let action = bindings.action(forMacKey: event.keyCode, inMenu: inMenu, inMap: inMap)
        else {
            // A menu swallows unbound keys so none reaches the world.
            if !inMenu {
                super.keyDown(with: event)
            } else if let letter = event.charactersIgnoringModifiers?.first {
                onMenuLetter?(letter)
            }
            return
        }
        if !inMenu, let name = action.helpEvent {
            onInputEvent?(name)
        }
        dispatcher.apply(action, .press)
        if
            inMenu, !action.isMenuCommand,
            bindings.action(forMacKey: event.keyCode, inMenu: false) == .activate
        {
            dispatcher.apply(.activate, .press)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == KeyCode.erase {
            onEraseHeld?(false)
        }
        // Menus act on key-down; a held direction's key-up reaches a menu that
        // reads held keys. Other one-shot actions have no key-up.
        guard
            let action = bindings.action(forMacKey: event.keyCode, inMenu: inMenu, inMap: inMap),
            action.sendsRelease || inMenu
        else {
            if !inMenu {
                super.keyUp(with: event)
            }
            return
        }
        dispatcher.apply(action, .release)
    }

    /// A modifier key bound to an action, such as Shift for run and Option for
    /// sprint, presses while its flag is set.
    override func flagsChanged(with event: NSEvent) {
        if
            !inMenu, DirectInputKeyCodes.modifierKeyCodes.contains(event.keyCode),
            let action = bindings.action(forMacKey: event.keyCode, inMenu: false),
            let flag = Self.modifierFlags[event.keyCode]
        {
            // Caps Lock reports its lock state, not the key: each change is one press.
            let pressed = flag == .capsLock || event.modifierFlags.contains(flag)
            dispatcher.apply(action, pressed ? .press : .release)
        }
        super.flagsChanged(with: event)
    }

    private static let modifierFlags: [UInt16: NSEvent.ModifierFlags] = [
        56: .shift, 60: .shift, 58: .option, 61: .option, 59: .control, 62: .control,
        55: .command, 54: .command, 57: .capsLock
    ]

    // MARK: - Pointer

    override func mouseDown(with event: NSEvent) {
        // A captured cursor is hidden and has no place on screen, so a click
        // there is the accept button.
        if inMenu {
            if captureMouse(0) {
                return
            }
            if captured {
                menuMode?.routeMenuInput(.button(itemMenuButton(0) ?? .accept))
                if bindings.action(forMouseButton: 0) == .activate {
                    menuMode?.routeMenuInput(.activate)
                }
            } else {
                menuMode?.routeMenuPointer(menuPointer(.pressed, event, button: 0))
            }
            return
        }
        // The first click captures the cursor; every later click fires its bound
        // action, attack by default. Look follows pointer motion, so the button is free.
        if captured {
            pressMouse(0)
        } else {
            captureCursor()
        }
    }

    override func mouseUp(with event: NSEvent) {
        // Dropped unconditionally rather than only while captured: a button
        // that went down inside the view and came up outside it must not leave
        // a bow drawn forever.
        input?.setAttackHeld(false)
        releaseMouse(0)
        // A captured cursor's press arrives as accept, but a menu that drags, such as
        // the loading screen, still needs to see the button come up.
        if inMenu {
            menuMode?.routeMenuPointer(menuPointer(.released, event, button: 0))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if inMap {
            holdMapTurn(true)
            return
        }
        // A held action, block by default, is a button-down/up pair. Menu mode
        // swallows it, except as the key the Controls page waits for and as `LeftEquip`.
        guard menuMode?.isMenuMode != true, captured else {
            if inMenu, captureMouse(1) {
                return
            }
            if inMenu, captured {
                menuMode?.routeMenuInput(.button(itemMenuButton(1) ?? .leftEquip))
            } else if inMenu {
                menuMode?.routeMenuPointer(menuPointer(.pressed, event, button: 1))
            } else {
                super.rightMouseDown(with: event)
            }
            return
        }
        pressMouse(1)
    }

    override func rightMouseUp(with event: NSEvent) {
        holdMapTurn(false)
        releaseMouse(1)
        if inMenu, !captured {
            menuMode?.routeMenuPointer(menuPointer(.released, event, button: 1))
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        let button = event.buttonNumber
        if inMenu {
            _ = captureMouse(button)
        } else if captured {
            pressMouse(button)
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        releaseMouse(event.buttonNumber)
    }

    /// The Controls page waiting for a key takes a mouse button too.
    private func pressMouse(_ button: Int) {
        guard let action = bindings.action(forMouseButton: button) else { return }
        if let name = action.helpEvent {
            onInputEvent?(name)
        }
        dispatcher.apply(action, .press)
    }

    private func releaseMouse(_ button: Int) {
        guard
            !inMenu, let action = bindings.action(forMouseButton: button), action.sendsRelease
        else { return }
        dispatcher.apply(action, .release)
    }

    override func mouseMoved(with event: NSEvent) {
        handleLook(event)
    }

    override func mouseDragged(with event: NSEvent) {
        handleLook(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        handleLook(event)
    }

    private func handleLook(_ event: NSEvent) {
        // Menu mode routes pointer motion to the menu layer instead of camera
        // look; capture state is irrelevant there.
        if inMenu {
            menuMode?.routeMenuInput(
                .pointer(deltaX: Float(event.deltaX), deltaY: Float(event.deltaY))
            )
            if !captured {
                menuMode?.routeMenuPointer(menuPointer(.moved, event))
            }
            return
        }
        guard captured else { return }
        // NSEvent.deltaY is positive when the pointer moves down (top-left
        // origin); negate so pointer-up -> look up.
        input?.addLook(right: Float(event.deltaX), up: Float(-event.deltaY))
        if event.deltaX != 0 || event.deltaY != 0 {
            onInputEvent?(GameInputAction.lookHelpEvent)
        }
    }

    // MARK: - Capture

    private func captureCursor() {
        guard !captured else { return }
        captured = true
        unsafe window?.makeFirstResponder(self)
        // Hides the cursor and detaches it from the pointer so we read pure
        // deltas and the cursor cannot leave the window.
        pointerCapture.engage()
    }

    /// A cursor menu shows the cursor; leaving it for play captures the cursor again,
    /// but only when that menu freed it.
    func setMenuCursorFree(_ free: Bool) {
        if free, captured {
            releaseCapture()
            freedForMenu = true
        } else if !free, freedForMenu {
            freedForMenu = false
            captureCursor()
        }
    }

    private func releaseCapture() {
        guard captured else { return }
        captured = false
        pointerCapture.release()
        // Drop held keys/deltas so nothing sticks while uncaptured.
        input?.releaseAll()
    }

    override func resignFirstResponder() -> Bool {
        releaseCapture()
        return super.resignFirstResponder()
    }
}

extension GameMetalView {
    /// True when the Controls page took the button as the key it waits for.
    private func captureMouse(_ button: Int) -> Bool {
        onCapturedKey?(InputCode.mouse(button)) == true
    }
}

extension GameMetalView {
    /// Key capture for the Controls page, then typed text for a name field.
    private func takeMenuKey(_ event: NSEvent) -> Bool {
        if let code = DirectInputKeyCodes.scanCode(event.keyCode), onCapturedKey?(code) == true {
            return true
        }
        guard
            !KeyCode.textKeysExcluded.contains(event.keyCode),
            let text = event.characters, !text.isEmpty,
            onTypedText?(text) == true else { return false }
        if event.keyCode == KeyCode.erase {
            onEraseHeld?(true)
        }
        return true
    }

    private func applyRepeat(_ event: NSEvent) {
        if !inMenu, bindings.action(forMacKey: event.keyCode, inMenu: false) == .activate {
            dispatcher.applyRepeat(.activate)
        }
    }
}

extension GameMetalView {
    /// With the map on top, its own keys win over the Menu Mode keys.
    private var inMap: Bool {
        menuMode?.topMenu == .mapMenu
    }
}

extension GameMetalView {
    /// The cursor stays in the middle of the view while the button turns the world map.
    private func holdMapTurn(_ held: Bool) {
        guard held != turnsMap else { return }
        turnsMap = held
        onMapTurnHeld?(held)
        guard !captured else { return }
        if held {
            placeCursor(.zero)
        }
        CGAssociateMouseAndMouseCursorPosition(held ? 0 : 1)
    }

    /// Puts the cursor at a place from the middle of the view, -1 to 1 with y up.
    func placeCursor(_ place: SIMD2<Float>) {
        guard
            !captured, let window = unsafe window, window.isKeyWindow,
            let screen = NSScreen.screens.first
        else { return }
        let point = CGPoint(
            x: bounds.midX + CGFloat(place.x) * bounds.width / 2,
            y: bounds.midY + CGFloat(isFlipped ? -place.y : place.y) * bounds.height / 2
        )
        let onScreen = window.convertPoint(toScreen: convert(point, to: nil))
        // Core Graphics counts down from the top left of the first screen.
        CGWarpMouseCursorPosition(CGPoint(x: onScreen.x, y: screen.frame.maxY - onScreen.y))
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        // A trackpad reports points; about 10 points count as one wheel step. A wheel event
        // is one step however many notches it carries, as in the game.
        let steps = event.hasPreciseScrollingDeltas
            ? Float(event.scrollingDeltaY) / 10 : (event.scrollingDeltaY > 0 ? 1 : -1)
        if inMenu {
            onMenuScroll?(steps)
        } else {
            onGameScroll?(steps)
        }
    }
}

extension GameMetalView {
    /// The cursor side effects of pointer capture. A headless route swaps in
    /// `.none` so its clicks take the `mouseDown` path without freezing the
    /// machine's own cursor.
    struct PointerCapture {
        let engage: () -> Void
        let release: () -> Void

        /// Hide the cursor and read raw deltas — what a captured window does.
        static let system = PointerCapture(
            engage: {
                NSCursor.hide()
                CGAssociateMouseAndMouseCursorPosition(0)
            },
            release: {
                CGAssociateMouseAndMouseCursorPosition(1)
                NSCursor.unhide()
            }
        )

        /// Track capture state and leave the cursor alone.
        static let none = PointerCapture(engage: {}, release: {})
    }
}

extension GameMetalView {
    /// Whether mouse button `button` is bound to the left attack rather than the right one;
    /// nil when it is bound to neither.
    private func isLeftAttack(_ button: Int) -> Bool? {
        switch bindings.action(forMouseButton: button) {
        case .attack: false
        case .block: true
        default: nil
        }
    }

    /// Over the lists that fill the hands, a press names the hand of its attack button.
    private func itemMenuButton(_ button: Int) -> MenuInputEvent.Button? {
        guard
            let top = menuMode?.topMenu, MenuRouter.handMenus.contains(top),
            let isLeft = isLeftAttack(button)
        else { return nil }
        return isLeft ? .leftEquip : .equip
    }

    private func menuPointer(
        _ phase: MenuPointerEvent.Phase,
        _ event: NSEvent,
        button: Int? = nil
    ) -> MenuPointerEvent {
        let point = convert(event.locationInWindow, from: nil)
        let top = isFlipped ? point.y : bounds.height - point.y
        var pointer = MenuPointerEvent(
            phase,
            location: SIMD2(Float(point.x), Float(top)),
            viewSize: SIMD2(Float(bounds.width), Float(bounds.height))
        )
        pointer.isRightButton = button.map { isLeftAttack($0) ?? ($0 == 1) } ?? false
        pointer.isShiftHeld = event.modifierFlags.contains(.shift)
        return pointer
    }
}
