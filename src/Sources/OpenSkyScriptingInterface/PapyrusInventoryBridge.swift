import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface

/// What the item natives reach. Items are load-order FormIDs.
public protocol PapyrusInventoryBridge: AnyObject {
    /// The stacks that went in; nil when the call cannot work.
    func addItem(
        _ source: ScriptItemSource, count: Int32, to holder: ReferenceKey
    ) -> [InventoryStack]?
    /// Moves the items into `other` when it is not nil. The stacks that left; nil when the
    /// call cannot work.
    func removeItem(
        _ source: ScriptItemSource, count: Int32, from holder: ReferenceKey,
        to other: ReferenceKey?
    ) -> [InventoryStack]?
    /// With `keepOwnership`, an item without an owner gets the holder as its owner.
    func removeAllItems(
        from holder: ReferenceKey, to other: ReferenceKey?, keepOwnership: Bool
    ) -> Bool
    /// Drops up to `count` in front of the holder. Nil when nothing was dropped.
    func dropItem(_ item: FormID, count: Int32, from holder: ReferenceKey) -> ReferenceKey?
    func itemCount(_ item: FormID, in holder: ReferenceKey) -> Int32?
    /// Gives the actor one first when it holds none. With `preventRemoval` the item stays
    /// on until a script unequips it.
    func equipItem(_ item: FormID, on actor: ReferenceKey, preventRemoval: Bool) -> Bool
    func unequipItem(_ item: FormID, on actor: ReferenceKey) -> Bool
    func setOutfit(_ outfit: FormID, on actor: ReferenceKey) -> Bool
    /// Stores the sleep outfit; the game never wears one.
    func setSleepOutfit(_ outfit: FormID, on actor: ReferenceKey) -> Bool
    func isEquipped(_ item: FormID, on actor: ReferenceKey) -> Bool?
    /// The outer nil means no inventory; the inner nil means an empty hand.
    func equippedWeapon(on actor: ReferenceKey, leftHand: Bool) -> FormID??
    func equippedShield(on actor: ReferenceKey) -> FormID??
    func unequipAll(on actor: ReferenceKey) -> Bool
    /// Takes off what covers biped slot `slot`. False without an actor or a valid slot.
    func unequipSlot(_ slot: Int32, on actor: ReferenceKey) -> Bool
    /// Nil for a form that is no item.
    func goldValue(of item: FormID) -> Int32?
    /// An apparatus's quality, 0 novice to 4 master. Nil for a form that is no apparatus.
    func apparatusQuality(of item: FormID) -> Int32?
    /// `Apparatus.SetQuality`. False for a form that is no apparatus.
    func setApparatusQuality(_ quality: Int32, of item: FormID) -> Bool
    /// The plugin inventory of `holder`, before any runtime change; nil when not resident.
    func baselineInventory(of holder: ReferenceKey) -> ReferenceInventoryState?
    /// Gives scripts to the holder's items that have none yet. False when it holds no items
    /// or is not resident.
    @discardableResult
    func addScriptsToItems(of holder: ReferenceKey) -> Bool
}
