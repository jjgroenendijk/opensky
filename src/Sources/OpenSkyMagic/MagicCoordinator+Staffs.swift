// The staff in each of an actor's hands, its enchantment as a spell, and its charge.
// See docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface

extension MagicCoordinator.CasterBridge {
    func staffSpell(in hand: SpellHand, of holder: ActorValueHolder) -> ResolvedSpell? {
        coordinator.heldStaves.heldStaff(of: holder, in: hand)?.spell
    }

    private func staff(casting spell: ResolvedSpell, of holder: ActorValueHolder) -> HeldStaff? {
        SpellHand.allCases.lazy
            .compactMap { [staves = coordinator.heldStaves] in
                staves.heldStaff(of: holder, in: $0)
            }
            .first { $0.spell.key == spell.key }
    }

    /// An unmetered staff never runs dry.
    func staffCharge(of spell: ResolvedSpell, on holder: ActorValueHolder) -> Float {
        guard let staff = staff(casting: spell, of: holder), let runtime = coordinator.effects
        else { return 0 }
        let charge = EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .charge(of: staff.profile, on: holder)
        return charge.isMetered ? charge.remaining : .infinity
    }

    func spendStaffCharge(
        _ amount: Float, of spell: ResolvedSpell, on holder: ActorValueHolder
    ) {
        guard let staff = staff(casting: spell, of: holder), let runtime = coordinator.effects
        else { return }
        EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .drain(staff.profile, by: amount, on: holder)
    }

    func returnStaffCharge(
        _ amount: Float, of spell: ResolvedSpell, on holder: ActorValueHolder
    ) {
        guard let staff = staff(casting: spell, of: holder), let runtime = coordinator.effects
        else { return }
        EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .recharge(staff.profile, by: amount, on: holder)
    }
}
