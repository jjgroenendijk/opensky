// What a placed or dropped arrow shows of its model
// (docs/skyrim/items/dropped-items.md#arrows-and-bolts-on-the-ground).

import OpenSkyFormatsCore
import OpenSkyFormatsESM

nonisolated extension PlacedReference {
    /// Nil for a base that is no ammunition. One with a swapped model is an arrow that hit.
    func ammunitionLook(baseType: FourCC) -> AmmunitionLook? {
        guard baseType == "AMMO" else { return nil }
        return modelOverride == nil ? .pile(Int(itemCount ?? 1)) : .landed
    }
}
