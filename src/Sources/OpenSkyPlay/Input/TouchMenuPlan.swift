// What the phone screen shows and does for each open menu: how a finger works there, and
// the buttons beside it for what a tap on the menu cannot say, such as the left hand
// (docs/opensky/ui/touch-controls.md).

import OpenSkyMenuAdapters
public import OpenSkyMenus
public import OpenSkyMenusInterface

public struct TouchMenuButton: Equatable, Sendable {
    public enum Command: Equatable, Sendable {
        case action(GameInputAction)
        case input(MenuInputEvent)
        /// Down while the finger is down.
        case hold(GameInputAction)
    }

    public let title: String
    /// The name of an SF Symbol.
    public let symbol: String
    public let command: Command

    init(_ title: String, _ symbol: String, _ command: Command) {
        self.title = title
        self.symbol = symbol
        self.command = command
    }
}

public struct TouchMenuPlan: Equatable, Sendable {
    public let style: TouchMenuStyle
    public let buttons: [TouchMenuButton]

    public init(menu: MenuIdentifier) {
        self = Self.plans[menu] ?? Self(.list, [Self.back])
    }

    private init(_ style: TouchMenuStyle, _ buttons: [TouchMenuButton]) {
        self.style = style
        self.buttons = buttons
    }

    private static let back = TouchMenuButton("Back", "chevron.backward", .action(.menuCancel))
    private static let use = TouchMenuButton("Use", "checkmark", .action(.menuAccept))
    private static let zoom = TouchMenuButton("Zoom", "magnifyingglass", .action(.itemZoom))
    private static let hands = [
        TouchMenuButton("Left hand", "l.circle", .input(.button(.leftEquip))),
        TouchMenuButton("Right hand", "r.circle", .input(.button(.equip)))
    ]
    private static let favourite = TouchMenuButton("Favourite", "star", .input(.button(.yButton)))

    private static let plans: [MenuIdentifier: Self] = [
        InventoryMenuController.identifier: Self(.items, [back] + hands + [
            TouchMenuButton("Drop", "arrow.down.to.line", .input(.button(.xButton))),
            favourite, zoom
        ]),
        MagicMenuCoordinator.identifier: Self(.items, [back] + hands + [favourite, zoom]),
        ContainerMenuController.containerIdentifier: Self(.items, [
            back, TouchMenuButton("Take or give", "checkmark", .action(.menuAccept)),
            TouchMenuButton("Take all", "tray.and.arrow.down", .input(.button(.xButton))),
            TouchMenuButton("Equip or read", "hand.raised", .input(.button(.equip))), zoom
        ]),
        ContainerMenuController.barterIdentifier: Self(.items, [
            back, TouchMenuButton("Buy or sell", "checkmark", .action(.menuAccept)), zoom
        ]),
        GiftMenuCoordinator.identifier: Self(.items, [back, use, zoom]),
        CraftingMenuCoordinator.identifier: Self(.items, [
            back, use, TouchMenuButton("Name or clear", "pencil", .input(.button(.yButton))), zoom
        ]),
        MapMenuCoordinator.identifier: Self(.map, [
            back, TouchMenuButton("Local map", "map", .action(.localMap)),
            TouchMenuButton("My place", "location", .action(.mapPlayerPosition)),
            TouchMenuButton("Marker", "mappin", .action(.placeMarker)),
            TouchMenuButton("Journal", "book.closed", .action(.mapJournal))
        ]),
        SkillsMenuCoordinator.identifier: Self(.list, [
            back, use, TouchMenuButton("Legendary", "sparkles", .input(.button(.yButton)))
        ]),
        LockpickingMenuController.identifier: Self(.lock, [
            back, TouchMenuButton("Turn the lock", "arrow.clockwise", .hold(.menuUp))
        ]),
        RaceMenuCoordinator.identifier: Self(.sliders, [
            TouchMenuButton("Done", "checkmark", .input(.button(.xButton)))
        ]),
        BookMenuCoordinator.identifier: Self(.list, [back, use]),
        TitleMenuCoordinator.identifier: Self(.list, [back]),
        MessageCoordinator.identifier: Self(.list, []),
        MoviePlayerCoordinator.identifier: Self(.film, []),
        LoadingScreenWorldAdapter.identifier: Self(.hold, [])
    ]
}
