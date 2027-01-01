public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyWorldState

/// What the world adapters use of `InventoryRuntime`.
public protocol InventoryRuntimePort: InventoryAccess, Sendable {
    @discardableResult func add(
        _ item: FormID,
        count: Int32,
        to holder: InventoryHolder
    ) throws -> ReferenceInventoryState
    var baselines: InventoryBaselineResolver { get }
    /// Runs `body` as an action on one menu row's `copy`: an equip wears it, a move takes it first.
    func acting<Result>(
        on copy: ItemCopy?, of item: FormID, in holder: InventoryHolder,
        _ body: () throws -> Result
    ) rethrows -> Result
    func count(of item: FormID, in holder: InventoryHolder) -> Int32
    /// Whoever holds what was `reference`, resident or not.
    func holder(of reference: ReferenceKey) -> InventoryHolder?
    func goldCount(of holder: InventoryHolder) -> Int32
    var goldFormID: FormID { get }
    func hasRuntimeInventory(_ holder: InventoryHolder) -> Bool
    func inventory(of holder: InventoryHolder) -> ReferenceInventoryState
    @discardableResult func remove(
        _ item: FormID,
        count: Int32,
        from holder: InventoryHolder
    ) throws -> ReferenceInventoryState
    /// Runs `body` as a menu move of one row: it takes the row's `copy` first, a worn one too.
    func movingRow<Result>(
        _ copy: ItemCopy?, of item: FormID, in holder: InventoryHolder,
        _ body: () throws -> Result
    ) rethrows -> Result
    func roll(of holder: InventoryHolder) -> LeveledRoll
    /// The embedded weapon check of a base whose 3D loaded with no behaviour graph.
    func pruneEmbeddedWeapons(of base: FormID, hasNode: (String) -> Bool)
    var store: WorldStateStore { get }
    func temperLevel(of item: FormID, in holder: InventoryHolder) -> Int32
    func transfer(
        _ item: FormID,
        count: Int32,
        from source: InventoryHolder,
        to destination: InventoryHolder
    ) throws
    /// What `holder` wears, each item with the quality of its best held copy.
    func wornItems(of holder: InventoryHolder) -> [(item: FormID, temperLevel: Int32)]
}
