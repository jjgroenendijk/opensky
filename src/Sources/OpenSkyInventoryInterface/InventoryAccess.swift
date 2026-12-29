// The seams other features reach inventories and equipment through.
// `InventoryRuntime` and `EquipmentRuntime` conform, and the composition root
// hands them over as these protocols.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Counts, gold, and stolen goods in one holder's inventory, over the
/// world-state store.
@MainActor
public protocol InventoryAccess {
    /// The plugin baselines behind every inventory, and the item index.
    var baselines: InventoryBaselineResolver { get }

    /// The gold item, `Gold001` in vanilla.
    var goldFormID: FormID { get }

    /// `holder`'s inventory, from its runtime component when it has one and
    /// from its plugin baseline when it does not.
    func inventory(of holder: InventoryHolder) -> ReferenceInventoryState

    /// How many of `item` `holder` carries.
    func count(of item: FormID, in holder: InventoryHolder) -> Int32

    /// How much gold `holder` carries.
    func goldCount(of holder: InventoryHolder) -> Int32

    /// Gives `holder` `count` more of `item`.
    ///
    /// - Throws: `InventoryError` for a non-positive count or an overflow.
    @discardableResult
    func add(_ item: FormID, count: Int32, to holder: InventoryHolder) throws
        -> ReferenceInventoryState

    /// Takes `count` of `item` out of `holder`.
    ///
    /// - Throws: `InventoryError` when `holder` has fewer, which writes nothing.
    @discardableResult
    func remove(_ item: FormID, count: Int32, from holder: InventoryHolder) throws
        -> ReferenceInventoryState

    /// Each held copy of `item`, best first. See docs/skyrim/items/item-copies.md.
    func copies(of item: FormID, in holder: InventoryHolder) -> [ItemCopy]

    /// One copy's gold value: its record, a made enchantment on it, and its temper.
    func value(of item: FormID, copy: ItemCopy) -> Int32

    /// Changes the first held copy of `item` that `matches`. False when none matches.
    @discardableResult
    func editCopy(
        of item: FormID,
        in holder: InventoryHolder,
        where matches: (ItemCopy) -> Bool,
        _ edit: (inout ItemCopy) -> Void
    ) -> Bool

    /// `inventory(of:)` with each stack's stolen part judged now, by the owners on its
    /// copies.
    func judgedInventory(of holder: InventoryHolder) -> ReferenceInventoryState

    /// Whether `copy` reads as stolen in the player's inventory, by its owner.
    func isStolen(_ item: FormID, copy: ItemCopy) -> Bool

    /// Clears the stolen flag on up to `count` copies of `item`. Returns how many changed.
    @discardableResult
    func clearStolen(_ item: FormID, count: Int32, in holder: InventoryHolder) -> Int32

    /// Moves every stolen stack from `source` to `destination`.
    func confiscateStolen(
        from source: InventoryHolder,
        to destination: InventoryHolder
    ) throws -> [InventoryStack]
}

extension InventoryAccess {
    public func judgedInventory(of holder: InventoryHolder) -> ReferenceInventoryState {
        inventory(of: holder)
    }

    public func isStolen(_: FormID, copy _: ItemCopy) -> Bool {
        false
    }
}

/// Equips and unequips items, with the hand and slot conflicts resolved.
@MainActor
public protocol EquipmentAccess {
    /// `holder`'s equipped items.
    func equipped(on holder: InventoryHolder) -> [FormID]

    /// What `item` occupies.
    func occupancy(of item: FormID) -> EquipmentOccupancy

    /// Equips `item` on `holder`, unequipping what it displaces.
    ///
    /// - Throws: `EquipmentError` when `holder` does not carry it or it cannot be worn.
    @discardableResult
    func equip(_ item: FormID, on holder: InventoryHolder) throws -> EquipmentChange

    /// Equips `item` into `hand`. Only a one-handed weapon goes to the left hand.
    @discardableResult
    func equip(
        _ item: FormID, on holder: InventoryHolder, hand: HandSlots
    ) throws -> EquipmentChange

    /// Unequips `item` on `holder`. Returns true when the stored state changed.
    @discardableResult
    func unequip(_ item: FormID, on holder: InventoryHolder) -> Bool

    /// Takes worn weapons and shields out of `hands`. Returns the items no longer worn.
    @discardableResult
    func emptyHands(_ hands: HandSlots, on holder: InventoryHolder) -> [FormID]

    /// Every hand a worn item holds.
    func heldHands(on holder: InventoryHolder) -> HandSlots

    /// The weapon in `holder`'s left hand, or nil.
    func leftHand(on holder: InventoryHolder) -> LeftHandHold?
}

extension EquipmentAccess {
    /// The hands that hold `item` now; both for a pair of one weapon.
    public func hands(of item: FormID, on holder: InventoryHolder) -> HandSlots {
        guard equipped(on: holder).contains(item) else { return [] }
        guard let left = leftHand(on: holder), left.item == item else {
            return occupancy(of: item).hands
        }
        return left.paired ? .bothHands : .leftHand
    }
}
