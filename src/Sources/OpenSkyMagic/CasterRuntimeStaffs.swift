// A staff casts its enchantment like a spell, but pays from the staff's charge, not
// magicka, and trains no skill. A higher school skill lowers the charge
// cost. See docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

/// The staffs actors hold and the charge on each.
@MainActor
public protocol StaffCharging: AnyObject {
    /// The enchantment of the staff in `hand`, as a spell, or nil.
    func staffSpell(in hand: SpellHand, of holder: ActorValueHolder) -> ResolvedSpell?
    /// Charge left on the held staff whose enchantment is `spell`.
    func staffCharge(of spell: ResolvedSpell, on holder: ActorValueHolder) -> Float
    func spendStaffCharge(_ amount: Float, of spell: ResolvedSpell, on holder: ActorValueHolder)
    /// Puts back what a cast that broke off had taken.
    func returnStaffCharge(_ amount: Float, of spell: ResolvedSpell, on holder: ActorValueHolder)
}

extension CasterRuntime {
    /// A held staff's spell, else the spellbook's record.
    func castable(_ key: ReferenceKey) -> ResolvedSpell? {
        staffSpells[key] ?? spellbook.record(key)
    }

    /// Whether `state` casts a spell or a staff that is held rather than thrown.
    func isConcentration(_ state: SpellCastState) -> Bool {
        state.spell.flatMap(castable)?.data?.castingType == .concentration
    }

    public var concentratingHands: [ConcentratingHand] {
        casts.compactMap { slot, state in
            guard
                state.phase == .concentrating,
                let key = state.spell,
                let spell = castable(key)
            else { return nil }
            var hand = ConcentratingHand(
                caster: slot.caster, hand: slot.hand, spell: spell, held: state.held
            )
            hand.dualEntries = state.isDualCast ? dualCastEntries(of: spell) : nil
            return hand
        }.sorted { ("\($0.caster)", $0.hand.rawValue) < ("\($1.caster)", $1.hand.rawValue) }
    }

    /// The staff in `hand` of `caster`, as a spell, and the charge it has left.
    public func heldStaff(
        of caster: ActorValueHolder, in hand: SpellHand
    ) -> (spell: ResolvedSpell, charge: Float)? {
        guard let staffs, let spell = staffs.staffSpell(in: hand, of: caster) else { return nil }
        return (spell, staffs.staffCharge(of: spell, on: caster))
    }

    /// What a cast of `spell` can spend: the staff's charge or the caster's magicka.
    func pool(for spell: ResolvedSpell, caster: ActorValueHolder) -> Float {
        guard spell.isStaff else { return values.current(of: caster).magicka }
        return staffs?.staffCharge(of: spell, on: caster) ?? 0
    }

    func pay(_ amount: Float, for spell: ResolvedSpell, caster: ActorValueHolder) {
        guard amount.isFinite, amount > 0 else { return }
        guard spell.isStaff else {
            values.damage(.magicka, by: amount, on: caster)
            return
        }
        staffs?.spendStaffCharge(amount, of: spell, on: caster)
    }
}
