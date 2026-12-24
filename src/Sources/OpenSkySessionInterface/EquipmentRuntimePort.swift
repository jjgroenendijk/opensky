public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// What the world adapters use of `EquipmentRuntime`.
public protocol EquipmentRuntimePort: EquipmentAccess, Sendable {
    associatedtype InventoryRuntime: InventoryRuntimePort
    var catalog: EquipmentCatalog { get }
    func equipped(on holder: InventoryHolder) -> [FormID]
    var inventory: InventoryRuntime { get }
}
