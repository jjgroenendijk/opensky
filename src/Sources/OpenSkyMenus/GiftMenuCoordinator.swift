// The gift menu `Actor.ShowGiftMenu` opens: the player gives items to an actor, or the
// actor gives items to the player. See docs/skyrim/ui/inventory-menu.md#gift-menu.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the gift menu needs from the app.
public protocol GiftMenuWorld: MenuScreenWorld {
    /// The giver's items: the player's when giving, else the actor's.
    func giftCategories(actor: ReferenceKey, request: GiftMenuRequest) -> [ItemListCategory]
    /// Moves one of `item` from the giver to the receiver; the outcome text.
    func give(_ item: FormID, actor: ReferenceKey, giving: Bool) -> String
    /// Why the receiver cannot take one of `item`, or nil when it can.
    func giftRefusal(_ item: FormID, actor: ReferenceKey, giving: Bool) -> String?
    /// The actor the player stands closest to.
    var nearestActor: ReferenceKey? { get }
}

public final class GiftMenuCoordinator: ItemListMenuScreen {
    public static let identifier: MenuIdentifier = "GiftMenu"
    public static let hint = "W/S: item   A/D: tab   E: give one   Esc: close"

    public private(set) var actor: ReferenceKey?
    public private(set) var request = GiftMenuRequest(giving: true)
    private weak var world: (any GiftMenuWorld)?

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any GiftMenuWorld)? = nil
    ) {
        self.world = world
        super.init(
            identifier: Self.identifier,
            movie: ItemListScreenMovie(
                path: ItemListMenuMovieBridge.giftMoviePath, title: "Gift", hint: Self.hint
            ),
            menuMode: menuMode, layer: (movies, hud), world: world
        )
    }

    @discardableResult
    public func open(actor: ReferenceKey, request: GiftMenuRequest) -> Bool {
        guard !isOpen, world != nil else { return false }
        self.actor = actor
        self.request = request
        lastResult = request.giving ? "Giving to \(actor)" : "Receiving from \(actor)"
        presentList()
        return true
    }

    @discardableResult
    func openNearest() -> Bool {
        guard let actor = world?.nearestActor else {
            lastResult = "Not opened: no actor nearby"
            return false
        }
        return open(actor: actor, request: GiftMenuRequest(giving: true))
    }

    override func loadCategories() -> [ItemListCategory] {
        guard let actor else { return [] }
        return world?.giftCategories(actor: actor, request: request) ?? []
    }

    override func choose(_ row: ItemListRow, alternate _: Bool) -> String {
        guard let actor, let world else { return "No actor" }
        let item = FormID(row.tag)
        if let refusal = world.giftRefusal(item, actor: actor, giving: request.giving) {
            world.showHUDNotification(refusal)
            return refusal
        }
        return world.give(item, actor: actor, giving: request.giving)
    }

    override func didClose() {
        actor = nil
    }
}

nonisolated extension InventoryMenuModel {
    /// The rows the gift list shows, with the name of each copy. `identities` gives an item
    /// and its keywords.
    public func giftRows(
        for request: GiftMenuRequest, identities: (FormID) -> Set<ReferenceKey>
    ) -> [ItemListRow] {
        allEntries.compactMap { entry in
            let known = identities(entry.item)
            let honest = request.shows(stolen: false, identities: known)
                ? entry.count - entry.stolenCount : 0
            let stolen = request.shows(stolen: true, identities: known) ? entry.stolenCount : 0
            guard honest + stolen > 0 else { return nil }
            return ItemListRow(
                tag: entry.item.rawValue, name: entry.name, count: honest + stolen
            )
        }
    }
}
