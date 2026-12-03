/// Opaque menu name. Mirrors Scaleform's string menu identity (for example
/// "InventoryMenu", "Console", "Dialogue Menu") without hardcoding any list;
/// the engine only compares identity, never interprets the name.
nonisolated public struct MenuIdentifier: Hashable, Sendable {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }
}

/// Ordered, duplicate-free stack of open menus. The top of the stack is the
/// focused menu that receives input first. Value type so callers can snapshot
/// and compare freely; `MenuModeController` owns the one live instance.
nonisolated public struct MenuStack: Equatable, Sendable {
    public private(set) var identifiers: [MenuIdentifier] = []

    public var isEmpty: Bool {
        identifiers.isEmpty
    }

    public var count: Int {
        identifiers.count
    }

    /// The focused menu (top of stack); nil in gameplay mode.
    public var top: MenuIdentifier? {
        identifiers.last
    }

    /// True when at least one menu is open, i.e. menu mode is active.
    public var isMenuMode: Bool {
        !identifiers.isEmpty
    }

    public func contains(_ identifier: MenuIdentifier) -> Bool {
        identifiers.contains(identifier)
    }

    /// Pushes a menu onto the top. A menu name is unique in the stack because
    /// Scaleform opens one instance per name, so pushing a name already open is
    /// a no-op that returns false, letting the caller detect the rejected
    /// duplicate rather than stacking two of the same menu.
    @discardableResult
    public mutating func push(_ identifier: MenuIdentifier) -> Bool {
        guard !identifiers.contains(identifier) else { return false }
        identifiers.append(identifier)
        return true
    }

    /// Pops the top menu. Returns the removed identifier, or nil when the stack
    /// is already empty, so a stray pop in gameplay mode is a harmless no-op.
    @discardableResult
    public mutating func pop() -> MenuIdentifier? {
        identifiers.popLast()
    }

    /// Removes a specific menu regardless of its position, because Scaleform can
    /// close a menu by name while others stay open. Returns true when the menu
    /// was open.
    @discardableResult
    public mutating func remove(_ identifier: MenuIdentifier) -> Bool {
        guard let index = identifiers.firstIndex(of: identifier) else { return false }
        identifiers.remove(at: index)
        return true
    }

    /// Closes every menu, returning to gameplay mode.
    public mutating func removeAll() {
        identifiers.removeAll()
    }

    public init(
        identifiers: [MenuIdentifier] = []
    ) {
        self.identifiers = identifiers
    }
}

nonisolated extension MenuIdentifier {
    /// The loading screen, which the menu stack shows over a cell load.
    public static let loadingMenu = MenuIdentifier("LoadingMenu")
    public static let inventoryMenu = MenuIdentifier("InventoryMenu")
    public static let containerMenu = MenuIdentifier("ContainerMenu")
    public static let barterMenu = MenuIdentifier("BarterMenu")
    public static let journalMenu = MenuIdentifier("Journal")
    public static let mapMenu = MenuIdentifier("MapMenu")
    public static let dialogueMenu = MenuIdentifier("Dialogue Menu")
    public static let statsMenu = MenuIdentifier("StatsMenu")
    public static let titleMenu = MenuIdentifier("Main Menu")
    public static let systemMenu = MenuIdentifier("SystemMenu")
    public static let raceMenu = MenuIdentifier("RaceSex Menu")
    public static let messageBoxMenu = MenuIdentifier("MessageBoxMenu")
    public static let craftingMenu = MenuIdentifier("Crafting Menu")
}

/// Whether a menu's movie loaded, and the error that stopped it.
nonisolated public struct MenuMovieState: Equatable, Sendable {
    public let isLoaded: Bool
    public let error: String?

    public init(isLoaded: Bool, error: String?) {
        self.isLoaded = isLoaded
        self.error = error
    }
}
