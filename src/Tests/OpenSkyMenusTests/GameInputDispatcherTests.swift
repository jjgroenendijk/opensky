// The input path the keyboard and the agent share: world actions reach the
// camera input, and a menu turns movement into menu events.

@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import Testing

@MainActor
private final class SpyMenuConsumer: MenuInputConsumer {
    private(set) var events: [MenuInputEvent] = []

    func handleMenuInput(_ event: MenuInputEvent) {
        events.append(event)
    }
}

@MainActor
struct GameInputDispatcherTests {
    private let input = CameraInputState()
    private let menuMode = MenuModeController()

    private var dispatcher: GameInputDispatcher {
        GameInputDispatcher(input: input, menuMode: menuMode)
    }

    @Test func heldActionsHoldUntilReleased() {
        dispatcher.apply(.forward, .press)
        dispatcher.apply(.block, .press)
        let held = input.makeInput(dt: 0.1)
        #expect(held.moveForward == 1)
        #expect(held.block)
        dispatcher.apply(.forward, .release)
        dispatcher.apply(.block, .release)
        let released = input.makeInput(dt: 0.1)
        #expect(released.moveForward == 0)
        #expect(!released.block)
    }

    @Test func oneShotActionsFireOnPressOnly() {
        dispatcher.apply(.jump, .release)
        #expect(!input.makeInput(dt: 0.1).jump)
        dispatcher.apply(.jump, .press)
        let pressed = input.makeInput(dt: 0.1)
        #expect(pressed.jump && pressed.jumpHeld)
        #expect(input.makeInput(dt: 0.1).jumpHeld, "the level stays while the key is down")
        dispatcher.apply(.jump, .release)
        #expect(!input.makeInput(dt: 0.1).jumpHeld)
        dispatcher.apply(.activate, .press)
        #expect(input.consumeActivation())
    }

    @Test func attackPressesAndHolds() {
        dispatcher.apply(.attack, .press)
        let pressed = input.makeInput(dt: 0.1)
        #expect(pressed.attack)
        #expect(pressed.attackHeld)
        dispatcher.apply(.attack, .release)
        #expect(!input.makeInput(dt: 0.1).attackHeld)
    }

    @Test func menuOpenersCallTheirMenus() {
        var opened: [String] = []
        let dispatcher = GameInputDispatcher(
            input: input,
            menuMode: menuMode,
            openJournal: { opened.append("journal") },
            openInventory: { opened.append("inventory") }
        )
        dispatcher.apply(.inventory, .press)
        dispatcher.apply(.journal, .press)
        #expect(opened == ["inventory", "journal"])
    }

    /// The Quick Stats key needs both the menu and the fighting controls.
    @Test(arguments: [PlayerControlGroup.menu, .fighting])
    func aLockedGroupStopsTheSkillsKey(group: PlayerControlGroup) {
        var ran: [GameInputAction] = []
        let dispatcher = GameInputDispatcher(
            input: nil, menuMode: nil, onCommand: { ran.append($0) },
            locks: PlayerControlLocks(disabled: [group])
        )
        dispatcher.apply(.skills, .press)
        #expect(ran.isEmpty)
        dispatcher.apply(.quicksave, .press)
        #expect(ran == [.quicksave])
    }

    /// A beast form keeps the journal, the wait key, the skills key (its perk tree), and
    /// jumping, and loses the inventory, the map, the camera switch, and the favourites.
    @Test func aBeastFormBlocksTheCharacterMenusAndFavourites() {
        var opened: [String] = []
        let dispatcher = GameInputDispatcher(
            input: input,
            menuMode: menuMode,
            openJournal: { opened.append("journal") },
            openInventory: { opened.append("inventory") },
            onCommand: { opened.append($0.rawValue) },
            locks: PlayerControlLocks(isBeastForm: true),
            onRefused: { opened.append("\($0)") }
        )
        for action: GameInputAction in [.inventory, .cameraMode, .hotkey1, .wait, .skills] {
            dispatcher.apply(action, .press)
        }
        dispatcher.apply(.journal, .press)
        dispatcher.apply(.jump, .press)
        #expect(opened == ["menusDisabled", "silent", "menusDisabled", "wait", "skills", "journal"])
        #expect(input.makeInput(dt: 0.1).jump)
    }

    /// An open fade drops the player's controls, the menu keys, and the hotkeys. A vehicle
    /// link lets the controls through, but not the menu keys. Quick saves always pass.
    @Test func aFadeDropsInputExceptTheControlsOfAVehicleRider() {
        var opened: [String] = []
        var locks = PlayerControlLocks()
        locks.isFaderOpen = true
        func dispatcher(_ locks: PlayerControlLocks) -> GameInputDispatcher {
            GameInputDispatcher(
                input: input, menuMode: menuMode,
                openJournal: { opened.append("journal") },
                openInventory: { opened.append("inventory") },
                onCommand: { opened.append($0.rawValue) }, locks: locks
            )
        }
        for action: GameInputAction in [.forward, .jump, .inventory, .journal, .hotkey1, .map] {
            dispatcher(locks).apply(action, .press)
        }
        dispatcher(locks).apply(.quicksave, .press)
        #expect(opened == ["quicksave"])
        #expect(input.makeInput(dt: 0.1).moveForward == 0)
        locks.hasVehicleLink = true
        dispatcher(locks).apply(.forward, .press)
        dispatcher(locks).apply(.tweenMenu, .press)
        #expect(input.makeInput(dt: 0.1).moveForward == 1)
        #expect(opened == ["quicksave"])
    }

    /// `DisablePlayerControls` locks its groups; a lock only shows the menu text. With
    /// `SetInChargen`'s message flag, Activate alone shows the bound-hands text.
    @Test func scriptLocksRefuseTheirGroups() {
        var refused: [PlayerControlRefusal] = []
        var locks = PlayerControlLocks(disabled: [.movement, .menu])
        var dispatcher: GameInputDispatcher {
            GameInputDispatcher(
                input: input, menuMode: menuMode, locks: locks, onRefused: { refused.append($0) }
            )
        }
        dispatcher.apply(.forward, .press)
        dispatcher.apply(.map, .press)
        dispatcher.apply(.sneak, .press)
        #expect(refused == [.silent, .menusDisabled])
        #expect(input.makeInput(dt: 0.1).moveForward == 0)
        locks.showsChargenMessage = true
        dispatcher.apply(.map, .press)
        dispatcher.apply(.forward, .press)
        #expect(Array(refused.suffix(2)) == [.menusDisabled, .silent])
    }

    /// The press, each held repeat, and the release of a locked Activate try the message.
    @Test func aLockedActivateTriesTheBoundHandsTextOnEachInput() {
        var refused: [PlayerControlRefusal] = []
        let locks = PlayerControlLocks(disabled: [.activate], showsChargenMessage: true)
        let dispatcher = GameInputDispatcher(
            input: input, menuMode: menuMode, locks: locks, onRefused: { refused.append($0) }
        )
        dispatcher.apply(.activate, .press)
        dispatcher.applyRepeat(.activate)
        dispatcher.applyRepeat(.forward)
        dispatcher.apply(.activate, .release)
        #expect(refused == [.chargenControls, .chargenControls, .chargenControls])
        #expect(!input.consumeActivation())
    }

    @Test func aMenuTurnsMovementIntoMenuEventsAndSwallowsTheRest() {
        let consumer = SpyMenuConsumer()
        menuMode.inputConsumer = consumer
        menuMode.present(MenuIdentifier("InventoryMenu"))
        #expect(dispatcher.apply(.forward, .press) == .menu(.move(.up)))
        #expect(dispatcher.apply(.menuDown, .release) == .menu(.release(.down)))
        #expect(dispatcher.apply(.menuCancel, .press) == .menu(.button(.cancel)))
        #expect(dispatcher.apply(.readyWeapon, .press) == .menu(.button(.xButton)))
        #expect(dispatcher.apply(.jump, .press) == .menu(.button(.yButton)))
        #expect(dispatcher.apply(.activate, .press) == .menu(.activate))
        #expect(dispatcher.apply(.sneak, .press) == .swallowed)
        #expect(consumer.events == [
            .move(.up), .release(.down), .button(.cancel), .button(.xButton), .button(.yButton),
            .activate
        ])
        #expect(input.makeInput(dt: 0.1).moveForward == 0)
    }

    /// F, the point of view key in play, is the item menus' `YButton`.
    @Test func thePointOfViewKeyMarksAFavouriteInAMenu() {
        let consumer = SpyMenuConsumer()
        menuMode.inputConsumer = consumer
        menuMode.present(MenuIdentifier("InventoryMenu"))
        #expect(dispatcher.apply(.cameraMode, .press) == .menu(.button(.yButton)))
    }

    @Test func theTweenMenuAndPauseKeysCancelInAMenu() {
        let consumer = SpyMenuConsumer()
        menuMode.inputConsumer = consumer
        menuMode.present(MenuIdentifier("TweenMenu"))
        #expect(dispatcher.apply(.tweenMenu, .press) == .menu(.button(.cancel)))
        #expect(dispatcher.apply(.pause, .press) == .menu(.button(.cancel)))
        #expect(dispatcher.apply(.tweenMenu, .release) == .swallowed)
        #expect(consumer.events == [.button(.cancel), .button(.cancel)])
    }

    /// The map's own keys run as commands on press, so the map can act on them.
    @Test func theMapsKeysRunAsCommandsInAMenu() {
        var commands: [GameInputAction] = []
        let dispatcher = GameInputDispatcher(
            input: input, menuMode: menuMode, onCommand: { commands.append($0) }
        )
        menuMode.present(MenuIdentifier("MapMenu"))
        #expect(dispatcher.apply(.localMap, .press) == .swallowed)
        #expect(dispatcher.apply(.mapJournal, .press) == .swallowed)
        #expect(dispatcher.apply(.mapPlayerPosition, .press) == .swallowed)
        #expect(dispatcher.apply(.localMap, .release) == .swallowed)
        #expect(dispatcher.apply(.itemZoom, .press) == .swallowed)
        #expect(commands == [.localMap, .mapJournal, .mapPlayerPosition, .itemZoom])
    }

    @Test func quickKeysInAMenuAreRefused() {
        var refused: [PlayerControlRefusal] = []
        let dispatcher = GameInputDispatcher(
            input: input, menuMode: menuMode, onRefused: { refused.append($0) }
        )
        menuMode.present(MenuIdentifier("InventoryMenu"))
        #expect(dispatcher.apply(.quicksave, .press) == .swallowed)
        #expect(dispatcher.apply(.quickload, .press) == .swallowed)
        #expect(refused == [.quickSaveWhilePaused, .quickLoadWhilePaused])
    }

    @Test func menuActionsDoNothingWithoutAMenu() {
        #expect(dispatcher.apply(.menuAccept, .press) == .noMenu)
    }

    @Test func everyActionNameRoundTrips() {
        for action in GameInputAction.allCases {
            #expect(GameInputAction(rawValue: action.rawValue) == action)
        }
    }
}
