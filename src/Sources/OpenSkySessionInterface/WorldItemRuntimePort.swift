public import OpenSkyCrimeInterface
public import OpenSkyInventoryInterface
public import OpenSkyWorldInterface

/// What the world adapters use of `WorldItemRuntime`.
public protocol WorldItemRuntimePort: AnyObject, Sendable {
    associatedtype InventoryRuntime: InventoryRuntimePort
    var inventory: InventoryRuntime { get }
    func isTheft(_ interaction: PlacedInteraction) -> Bool
    /// The owner a show-owner container (`CONT` flag 0x04) names in its prompt.
    func shownOwner(of interaction: PlacedInteraction) -> ReferenceOwner?
    var player: InventoryHolder { get }
    var dropDistance: Float { get }
    var keptDropTurn: Float? { get }
}
