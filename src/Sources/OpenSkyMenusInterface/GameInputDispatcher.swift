// Logical game actions and the one place they turn into game input. The
// keyboard and the agent control server both call it, so the game cannot tell
// a key press from an injected one (docs/opensky/tools/agent-control.md).

import OpenSkyRendering
public import OpenSkyScriptingInterface

/// One logical action. The raw value is the name `openskycli game input` takes.
nonisolated public enum GameInputAction: String, CaseIterable, Sendable {
    case forward, back, left, right, up, down
    case run, sprint, sneak, jump, activate, attack, block, shout
    case readyWeapon, cameraMode, journal, inventory, skills
    case map, magic, wait, quicksave, quickload, pause
    /// The map's `PlacePlayerMarker` key; it does nothing outside the map.
    case placeMarker
    /// The map's `LocalMap`, `Journal`, and `PlayerPosition` keys: switch the view, leave
    /// for the journal, or put the view back on the player.
    case localMap, mapJournal, mapPlayerPosition
    /// The item menus' `Item Zoom` key.
    case itemZoom
    case menuUp, menuDown, menuLeft, menuRight, menuAccept, menuCancel
    case hotkey1, hotkey2, hotkey3, hotkey4, hotkey5, hotkey6, hotkey7, hotkey8
    /// The Tween menu key (Tab) and the favourites key (Q).
    case tweenMenu, favorites
    /// Auto-Move and Toggle Always Run flip a state, as Sneak does.
    case autoMove, toggleAlwaysRun

    /// A key only one open menu reads, such as the map; it runs as a command on press.
    public var isMenuCommand: Bool {
        switch self {
        case .placeMarker, .localMap, .mapJournal, .mapPlayerPosition, .itemZoom: true
        default: false
        }
    }

    /// A held action stays down until released; the rest fire once on press.
    public var isHeld: Bool {
        switch self {
        case .forward, .back, .left, .right, .up, .down, .run, .sprint, .attack, .block, .shout:
            true
        default: false
        }
    }

    /// Activate also sends its release, so holding it on a follower opens command mode.
    public var sendsRelease: Bool {
        isHeld || isMenuMove || self == .activate || self == .cameraMode
    }

    /// A menu direction repeats while down, so its press always gets a release.
    public var isMenuMove: Bool {
        switch self {
        case .menuUp, .menuDown, .menuLeft, .menuRight: true
        default: false
        }
    }

    /// A beast form cannot open the character menus or the map, switch the camera, or
    /// use favourites (UESP "Skyrim:Lycanthropy", "Skyrim:Vampire Lord"). The skills key
    /// stays: it opens the form's perk tree.
    var isBlockedInBeastForm: Bool {
        switch self {
        case .inventory, .magic, .map, .cameraMode, .favorites: true
        default: hotkeySlot != nil
        }
    }

    /// The `DisablePlayerControls` group that locks this action, or nil when none does.
    /// The wait key and the favourites open menus, so the menu group locks them.
    var controlGroup: PlayerControlGroup? {
        switch self {
        case .forward, .back, .left, .right, .up, .down, .run, .sprint, .jump, .autoMove,
             .toggleAlwaysRun: .movement
        case .attack, .block, .shout, .readyWeapon: .fighting
        case .cameraMode: .camSwitch
        case .sneak: .sneaking
        case .activate: .activate
        case .journal: .journal
        case .inventory, .magic, .map, .skills, .wait, .tweenMenu, .favorites: .menu
        default: hotkeySlot != nil ? .menu : nil
        }
    }

    /// A key that opens a menu, or a hotkey: dropped during a fade, also on a vehicle.
    var opensMenu: Bool {
        [.journal, .pause].contains(self) || [.menu, .journal].contains(controlGroup)
    }

    /// Map, magic, wait, saves, pause, skills, and the hotkeys: the app carries these out.
    var isAppCommand: Bool {
        [.map, .magic, .wait, .quicksave, .quickload, .pause, .skills, .tweenMenu, .favorites]
            .contains(self)
            || hotkeySlot != nil
    }

    /// The favourites slot, 1 to 8, a hotkey action uses.
    public var hotkeySlot: Int? {
        let hotkeys: [Self] = [
            .hotkey1, .hotkey2, .hotkey3, .hotkey4, .hotkey5, .hotkey6, .hotkey7, .hotkey8
        ]
        return hotkeys.firstIndex(of: self).map { $0 + 1 }
    }

    var moveKey: CameraInputState.MoveKey? {
        switch self {
        case .forward: .forward
        case .back: .back
        case .left: .left
        case .right: .right
        case .up: .up
        case .down: .down
        default: nil
        }
    }

    /// The menu event this action sends while a menu owns input. W, A, S and D
    /// steer a menu as the arrow keys do.
    var menuDirection: MenuInputEvent.Direction? {
        switch self {
        case .forward, .menuUp: .up
        case .back, .menuDown: .down
        case .left, .menuLeft: .left
        case .right, .menuRight: .right
        default: nil
        }
    }
}

nonisolated public enum GameInputPhase: Sendable {
    case press
    case release
}

/// Applies actions to the camera input and the menu layer. A value: the view
/// and the agent each build one over the same shared state.
public struct GameInputDispatcher {
    public enum Outcome: Equatable {
        /// The world input took it.
        case world
        /// A menu got this event.
        case menu(MenuInputEvent)
        /// A menu owns input and has no use for this action.
        case swallowed
        /// No menu is open, so a menu action does nothing.
        case noMenu
    }

    public let input: (any CameraInputReceiving)?
    public let menuMode: (any MenuInputRouting)?
    public let openJournal: (() -> Void)?
    public let openInventory: (() -> Void)?
    /// Map, magic, wait, saves, pause, and skills: commands the app carries out.
    public let onCommand: ((GameInputAction) -> Void)?
    /// What scripts and a beast form have locked; a locked action does nothing.
    public let locks: PlayerControlLocks
    /// A locked action the player pressed, so the shell can show the game's text.
    public let onRefused: ((PlayerControlRefusal) -> Void)?

    public init(
        input: (any CameraInputReceiving)?,
        menuMode: (any MenuInputRouting)?,
        openJournal: (() -> Void)? = nil,
        openInventory: (() -> Void)? = nil,
        onCommand: ((GameInputAction) -> Void)? = nil,
        locks: PlayerControlLocks = .none,
        onRefused: ((PlayerControlRefusal) -> Void)? = nil
    ) {
        self.input = input
        self.menuMode = menuMode
        self.openJournal = openJournal
        self.openInventory = openInventory
        self.onCommand = onCommand
        self.locks = locks
        self.onRefused = onRefused
    }

    @discardableResult
    public func apply(_ action: GameInputAction, _ phase: GameInputPhase) -> Outcome {
        if menuMode?.isMenuMode == true {
            return applyToMenu(action, phase)
        }
        switch action {
        case .menuUp, .menuDown, .menuLeft, .menuRight, .menuAccept, .menuCancel:
            return .noMenu
        default:
            applyToWorld(action, pressed: phase == .press)
            return .world
        }
    }

    private func applyToMenu(_ action: GameInputAction, _ phase: GameInputPhase) -> Outcome {
        if phase == .press, action == .quicksave || action == .quickload {
            onRefused?(action == .quicksave ? .quickSaveWhilePaused : .quickLoadWhilePaused)
            return .swallowed
        }
        if action.isMenuCommand {
            if phase == .press {
                onCommand?(action)
            }
            return .swallowed
        }
        let event: MenuInputEvent? = switch (action, phase) {
        case (.menuAccept, .press): .button(.accept)
        // In Menu Mode, the Tween Menu and Pause keys are Cancel, as the controlmap says.
        case (.menuCancel, .press), (.tweenMenu, .press), (.pause, .press): .button(.cancel)
        case (.activate, .press): .activate
        case (.readyWeapon, .press): .button(.xButton)
        case (.jump, .press), (.cameraMode, .press): .button(.yButton)
        case (_, .press): action.menuDirection.map { .move($0) }
        case (_, .release): action.menuDirection.map { .release($0) }
        }
        guard let event else { return .swallowed }
        menuMode?.routeMenuInput(event)
        return .menu(event)
    }

    /// A held key's repeat. Only a locked Activate reacts: each repeat tries its message.
    public func applyRepeat(_ action: GameInputAction) {
        guard action == .activate, menuMode?.isMenuMode != true else { return }
        if let refusal = refusal(of: action) {
            onRefused?(refusal)
        }
    }

    /// Whether an open fade drops this press. The console and the quick saves stay.
    private func fadeDrops(_ action: GameInputAction) -> Bool {
        guard locks.isFaderOpen else { return false }
        return action.opensMenu || (!locks.hasVehicleLink && action.controlGroup != nil)
    }

    private func applyToWorld(_ action: GameInputAction, pressed: Bool) {
        if pressed, fadeDrops(action) {
            return
        }
        // The press of a locked control is dropped. Activate's release tries its message
        // too, and still lets go, so a hold that began before the lock does not stick.
        if pressed || action == .activate, let refusal = refusal(of: action) {
            onRefused?(refusal)
            if pressed {
                return
            }
        }
        if action.isHeld {
            applyHeld(action, pressed: pressed)
            return
        }
        guard pressed else {
            applyRelease(action)
            return
        }
        applyPress(action)
    }

    private func applyPress(_ action: GameInputAction) {
        switch action {
        case .sneak: input?.toggleSneak()
        case .jump:
            input?.requestJump()
            input?.setJumpHeld(true)
        case .activate: input?.requestActivation()
        case .readyWeapon: input?.requestWeaponToggle()
        case .cameraMode: input?.pressPointOfView()
        case .autoMove: input?.toggleAutoMove()
        case .toggleAlwaysRun: input?.toggleAlwaysRun()
        case .journal: openJournal?()
        case .inventory: openInventory?()
        default:
            if action.isAppCommand {
                onCommand?(action)
            }
        }
    }

    private func refusal(of action: GameInputAction) -> PlayerControlRefusal? {
        guard let group = action.controlGroup else { return nil }
        // The Quick Stats key needs the fighting controls too.
        if action == .skills, let refusal = locks.refusal(for: .fighting) {
            return refusal
        }
        return locks.refusal(for: group, beastLocked: action.isBlockedInBeastForm)
    }

    private func applyRelease(_ action: GameInputAction) {
        switch action {
        case .activate: input?.releaseActivation()
        case .jump: input?.setJumpHeld(false)
        case .cameraMode: input?.releasePointOfView()
        default: break
        }
    }

    private func applyHeld(_ action: GameInputAction, pressed: Bool) {
        if let move = action.moveKey {
            if pressed {
                input?.press(move)
            } else {
                input?.release(move)
            }
            return
        }
        switch action {
        case .run: input?.setBoost(pressed)
        case .sprint: input?.setSprint(pressed)
        case .block: input?.setBlocking(pressed)
        case .shout: input?.setShouting(pressed)
        case .attack:
            // One press gives both signals: melee latches on the edge, archery
            // draws while the button stays down.
            if pressed {
                input?.requestAttack()
            }
            input?.setAttackHeld(pressed)
        default: break
        }
    }
}

nonisolated extension GameInputAction {
    /// Looking around with the pointer ends a "Look" help message, as in the game.
    public static let lookHelpEvent = "Look"

    /// The help message event this action ends, as a key press does in the game.
    public var helpEvent: String? {
        switch self {
        case .activate: "Activate"
        case .jump: "Jump"
        case .sneak: "Sneak"
        default: nil
        }
    }
}
