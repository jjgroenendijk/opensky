// Gives an NPC's two hands the items its combat AI chose
// (docs/skyrim/combat/equipment.md#changing-what-is-held).

import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkySessionInterface

@MainActor
struct CombatHandChange {
    let equipment: any EquipmentAccess
    let holder: InventoryHolder
    /// Nil leaves the spells of the hands alone.
    var spells: CombatSpellHands?

    /// A hand `set` leaves out is emptied first, so a pair of one weapon loses its copy there.
    func hold(_ set: CombatHeldSet) throws {
        spells?.unready(keeping: set.spells)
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
        try spells?.ready(set.spells, inventory: holder)
    }
}

/// The spells and scrolls readied in the hands of one NPC.
@MainActor
struct CombatSpellHands {
    let book: any SpellbookRuntimePort
    let holder: ActorValueHolder

    /// Takes every spell out of a hand that is to hold something else.
    func unready(keeping wanted: [SpellHand: ReferenceKey]) {
        let now = book.state(of: holder)
        for hand in SpellHand.allCases {
            if let spell = now.spell(in: hand), spell != wanted[hand] {
                book.unequip(hand, on: holder)
            }
        }
    }

    func ready(_ wanted: [SpellHand: ReferenceKey], inventory: InventoryHolder) throws {
        for hand in SpellHand.allCases {
            if let spell = wanted[hand], book.state(of: holder).spell(in: hand) != spell {
                try book.equip(spell, in: hand, on: holder, inventory: inventory)
            }
        }
    }
}
