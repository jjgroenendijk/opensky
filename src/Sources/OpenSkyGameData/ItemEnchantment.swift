import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The ENCH link a weapon or armor carries, resolved against the load order when
/// a resolver was supplied.
nonisolated public struct ItemEnchantment: Equatable, Sendable {
    /// EITM exactly as the record writes it, relative to its own plugin.
    let link: FormID
    /// EAMT, the fully charged value. Weapons only: ARMO has no charge field.
    public let charge: UInt16?
    /// The winning ENCH identity, or nil when no resolver was supplied or the
    /// link is dangling.
    public let resolvedID: ResolvedFormID?
}

/// Resolves an item's EITM through an `EnchantmentStore`. Held by
/// `ItemDefinitionStore` so the per-record projections can name the winning
/// enchantment without each of them knowing about the load order.
nonisolated public struct ItemEnchantmentResolver: Sendable {
    public let store: EnchantmentStore
    /// The plugin the records being indexed came from; EITM is relative to it.
    public let pluginName: String

    func resolve(_ link: FormID?, charge: UInt16?) -> ItemEnchantment? {
        guard let link else { return nil }
        return ItemEnchantment(
            link: link,
            charge: charge,
            resolvedID: store.resolvedID(link, fromPlugin: pluginName)
        )
    }

    public init(store: EnchantmentStore, pluginName: String) {
        self.store = store
        self.pluginName = pluginName
    }
}
