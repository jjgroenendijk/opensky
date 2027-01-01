// The staff in an actor's hand, with its enchantment and the charge it has left.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface

extension MagicCoordinator.HeldStaves {
    /// The staff `holder` holds in `hand`, or nil.
    func heldStaff(of holder: ActorValueHolder, in hand: SpellHand) -> HeldStaff? {
        heldEnchantment(of: holder, in: hand, where: \.isStaff)
    }

    /// The item in `hand` whose enchantment passes `accepts`, with it as a spell.
    func heldEnchantment(
        of holder: ActorValueHolder, in hand: SpellHand,
        where accepts: (ItemEnchantmentProfile) -> Bool
    ) -> HeldStaff? {
        guard
            let equipment = coordinator.world.equipment,
            let store = coordinator.enchantmentStore,
            let items = coordinator.world.inventory?.baselines.items
        else { return nil }
        let owner = InventoryHolder(actor: holder)
        let left = equipment.leftHand(on: owner)
        let held = switch hand {
        case .left: [left?.item].compactMap(\.self)
        case .right: equipment.equipped(on: owner)
            .filter { $0 != left?.item || left?.paired == true }
        }
        for item in held {
            guard
                let profile = coordinator.weaponEnchantments.enchantmentProfile(
                    of: item,
                    on: owner
                ),
                accepts(profile),
                let id = items.definition(item)?.enchantment?.resolvedID,
                let enchantment = store.enchantment(id)
            else { continue }
            return HeldStaff(profile: profile, spell: enchantment.staffSpell)
        }
        return nil
    }

    /// The player's staff for a readout, the right hand's first: the item, its enchantment,
    /// and its charge.
    func playerStaff() -> (staff: HeldStaff, charge: EnchantmentCharge)? {
        guard
            let staff = heldStaff(of: .player, in: .right) ?? heldStaff(of: .player, in: .left),
            let runtime = coordinator.effects
        else { return nil }
        let charge = EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .charge(of: staff.profile, on: .player)
        return (staff, charge)
    }
}
