// Routes menu keys and pointer events to the menu on top of the stack.

import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface

/// The lists whose rows go into a hand.
public enum MenuHands {
    public static let menus: Set<MenuIdentifier> = [
        InventoryMenuController.identifier, MagicMenuCoordinator.identifier
    ]
}

final class MenuRouter {
    private let hotkeys: MenuHotkeys
    let ticks: MenuFrameTick
    private let routeHosts: MenuRoutes
    let monitor = GamepadMonitor()
    var gamepads: any GamepadMonitorPort {
        monitor
    }

    init(game: some MenuHotkeyHost & MenuTickHost & MenuRouteHosts) {
        hotkeys = MenuHotkeys(game: game)
        ticks = MenuFrameTick(game: game, play: game)
        routeHosts = MenuRoutes(play: game, front: game)
    }

    /// The bound keys that open a menu or save, outside any menu, and the map's own keys.
    func run(_ action: GameInputAction) {
        hotkeys.run(action)
    }

    /// The one menu input consumer routes by the top of the menu stack. Each
    /// route checks that its own menu is open.
    func route(_ event: MenuInputEvent) {
        routes.route(event, top: routeHosts.front.menuMode.topMenu)
    }

    private lazy var routes = routeHosts.keyTable()

    /// The menus whose movie hit tests the cursor, so it must be visible.
    static let cursorMenus: [MenuIdentifier] = [
        TitleMenuCoordinator.identifier, RaceMenuCoordinator.identifier,
        MessageCoordinator.identifier, SystemMenuCoordinator.identifier,
        InventoryMenuController.identifier,
        ContainerMenuController.containerIdentifier, ContainerMenuController.barterIdentifier
    ] + MenuScreens.cursorMenus

    /// A script opens the race menu during play, while look holds the cursor.
    func menuCursorFree(for route: InputRoute) -> Bool {
        route == .menu && routeHosts.front.menuMode.topMenu.map(Self.cursorMenus.contains) == true
    }

    /// A menu whose movie hit tests the cursor gets it. The other menus take a
    /// press as their accept button.
    func route(_ event: MenuPointerEvent) {
        let top = routeHosts.front.menuMode.topMenu
        // Only the container menu acts the same on both buttons.
        if event.isRightButton, top != ContainerMenuController.containerIdentifier {
            if event.phase == .pressed {
                route(.button(.leftEquip))
            }
            return
        }
        if let route = top.flatMap({ pointerRoutes[$0] }) {
            route(event)
        } else if event.phase == .pressed {
            route(.button(top.map(MenuHands.menus.contains) == true ? .equip : .accept))
        }
    }

    /// The menus whose movie takes the cursor itself.
    private var pointerRoutes: [MenuIdentifier: (MenuPointerEvent) -> Void] {
        routeHosts.pointerTable()
    }
}
