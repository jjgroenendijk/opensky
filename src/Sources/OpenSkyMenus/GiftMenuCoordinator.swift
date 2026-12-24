// The gift menu `Actor.ShowGiftMenu` opens: the player gives items to an actor, or the
// actor gives items to the player. See docs/skyrim/ui/inventory-menu.md#gift-menu.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import OpenSkyMenusInterface

/// What the gift menu needs from the app.
public protocol GiftMenuWorld: ItemPreviewWorld {
    /// The giver's items: the player's when giving, else the actor's.
    func giftCategories(actor: ReferenceKey, request: GiftMenuRequest) -> [ItemListCategory]
    /// Moves one item of `row` from the giver to the receiver.
    func give(_ row: ItemListRow, actor: ReferenceKey, giving: Bool) -> GiftMove
    /// The gift menu a script waits for closed; `total` is what the native returns.
    func answerGiftMenu(token: UInt64, total: Int32)
    /// Why the receiver cannot take one of `item`, or nil when it can.
    func giftRefusal(_ item: FormID, actor: ReferenceKey, giving: Bool) -> String?
    /// The actor the player stands closest to.
    var nearestActor: ReferenceKey? { get }
}

/// What one pick in the gift menu did.
nonisolated public struct GiftMove: Equatable, Sendable {
    public var text: String
    public var moved: Bool

    public init(text: String, moved: Bool) {
        self.text = text
        self.moved = moved
    }
}

public final class GiftMenuCoordinator: ItemListMenuScreen {
    public static let identifier: MenuIdentifier = "GiftMenu"
    public static let hint = "W/S: item   A/D: tab   E: give one   Esc: close"

    public private(set) var actor: ReferenceKey?
    public private(set) var request = GiftMenuRequest(giving: true)
    /// The gold value of every item moved since the menu opened, given or taken.
    public private(set) var movedValue: Int32 = 0
    private weak var world: (any GiftMenuWorld)?
    /// Above the message boxes' tokens and below the object animations'.
    static let firstToken: UInt64 = 1 << 44
    private var nextToken = firstToken
    private var waitingToken: UInt64?

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any GiftMenuWorld)? = nil,
        itemPreview: ItemPreviewControls? = nil
    ) {
        self.world = world
        super.init(
            identifier: Self.identifier,
            movie: ItemListScreenMovie(
                path: ItemListMenuMovieBridge.giftMoviePath, title: "Gift", hint: Self.hint
            ),
            menuMode: menuMode, layer: (movies, hud), world: world,
            itemPreview: itemPreview
        )
    }

    @discardableResult
    public func open(actor: ReferenceKey, request: GiftMenuRequest) -> Bool {
        guard !isOpen, world != nil else { return false }
        self.actor = actor
        self.request = request
        movedValue = 0
        lastResult = request.giving ? "Giving to \(actor)" : "Receiving from \(actor)"
        presentList()
        return true
    }

    /// Opens the menu for a script, which waits on the token until the menu closes. Nil when
    /// no menu opened, such as while another gift menu waits.
    public func openForScript(actor: ReferenceKey, request: GiftMenuRequest) -> UInt64? {
        guard open(actor: actor, request: request) else { return nil }
        let token = nextToken
        nextToken += 1
        waitingToken = token
        return token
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

    override func previewModel() -> ItemPreviewModel? {
        model.selected.flatMap { world?.previewModel(ofItem: FormID($0.tag)) }
    }

    override func choose(_ row: ItemListRow, alternate _: Bool) -> String {
        guard let actor, let world else { return "No actor" }
        let item = FormID(row.tag)
        if let refusal = world.giftRefusal(item, actor: actor, giving: request.giving) {
            world.showHUDNotification(refusal)
            return refusal
        }
        let move = world.give(row, actor: actor, giving: request.giving)
        if move.moved {
            movedValue = Int32(clamping: Int64(movedValue) + Int64(row.value))
        }
        return move.text
    }

    override func activateMovie(_ runtime: SWFMovieRuntime) {
        super.activateMovie(runtime)
        ItemListMenuMovieBridge.setGiftInfo(giving: request.giving, runtime: runtime)
    }

    override func didClose() {
        actor = nil
        if let token = waitingToken {
            waitingToken = nil
            world?.answerGiftMenu(token: token, total: movedValue)
        }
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
            var row = ItemListRow(
                tag: entry.item.rawValue, name: entry.name, count: honest + stolen
            )
            row.value = entry.value
            row.copy = entry.copy
            return row
        }
    }
}
