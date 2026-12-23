// Gives an NPC's two hands the items its combat AI chose
// (docs/skyrim/combat/equipment.md#changing-what-is-held).

import OpenSkyCombat
import OpenSkyGameData
import OpenSkyInventoryInterface

@MainActor
struct CombatHandChange {
    let equipment: any EquipmentAccess
    let holder: InventoryHolder

    /// A hand `set` leaves out is emptied first, so a pair of one weapon loses its copy there.
    func hold(_ set: CombatHeldSet) throws {
        var emptied: HandSlots = []
        if set.right == nil {
            emptied.formUnion(.rightHand)
        }
        if set.left == nil {
            emptied.formUnion(.leftHand)
        }
        if !emptied.isEmpty {
            equipment.emptyHands(emptied, on: holder)
        }
        if let right = set.right {
            try equipment.equip(right, on: holder, hand: .rightHand)
        }
        if let left = set.left, equipment.occupancy(of: left).hands != .bothHands {
            try equipment.equip(left, on: holder, hand: .leftHand)
        }
    }
}
