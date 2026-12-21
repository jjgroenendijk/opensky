import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData

/// Why an actor does not trade now.
nonisolated public enum BarterOpenRefusal: Error, Equatable, Sendable {
    case notAMerchant
    /// The actor stands in no loaded cell.
    case actorNotLoaded
    /// The chest's stock is a leveled list, so an unstreamed chest is refused
    /// rather than shown empty.
    case chestNotResident(factionName: String)
    /// The vendor is closed, away from its place, or fails a condition.
    case notTrading(factionName: String, VendorUnavailability)
}

/// The merchant side of one barter: the vendor and the inventory it sells from.
nonisolated public struct BarterCounterparty: Equatable, Sendable {
    public let vendor: Vendor
    public let holder: InventoryHolder
    /// The vendor's own inventory when `holder` is its chest: both trade together.
    public var ownStock: InventoryHolder?

    public init(
        vendor: Vendor,
        holder: InventoryHolder
    ) {
        self.vendor = vendor
        self.holder = holder
    }
}
