// The rows whose hands the inventory alone does not tell: a readied scroll, which the
// spellbook holds, and a two-handed weapon. See docs/skyrim/ui/inventory-menu.md#list-data.

public import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated extension InventoryMenuModel {
    /// A readied scroll shows the plain equip icon, whatever hand holds it. A two-handed
    /// weapon holds both hands. Split copies mark only the first row of an item.
    public mutating func markHands(scrolls: Set<FormID>, twoHanded: (FormID) -> Bool) {
        var unmarked = scrolls
        for index in allEntries.indices {
            let item = allEntries[index].item
            if unmarked.remove(item) != nil {
                allEntries[index].isEquipped = true
            } else if allEntries[index].hands == .rightHand, twoHanded(item) {
                allEntries[index].hands = .bothHands
            }
        }
    }
}
