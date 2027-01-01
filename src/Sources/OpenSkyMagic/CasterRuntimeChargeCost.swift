// The cost of a fire-and-forget spell is taken evenly while it charges, and comes back when
// the cast breaks off. See docs/skyrim/magic/spellcasting.md#the-cast.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension CasterRuntime {
    /// Rounding of many small payments must not refuse a caster that holds the exact cost.
    private static let costTolerance: Float = 0.01

    /// Takes the share of the cost that the charge has reached. False when less is left than
    /// the cast still has to pay; what was paid is lost then.
    func payCharge(
        of spell: ResolvedSpell, state: inout SpellCastState, caster: ActorValueHolder
    ) -> Bool {
        let time = chargeTime(of: spell, dual: state.isDualCast)
        guard time > 0, spell.data?.castingType != .concentration else { return true }
        let cost = castCost(of: spell, dual: state.isDualCast, caster: caster)
        let available = pool(for: spell, caster: caster)
        guard cost - state.magickaSpent <= available + Self.costTolerance else { return false }
        let due = cost * min(1, state.charged / time) - state.magickaSpent
        guard due > 0 else { return true }
        pay(min(due, available), for: spell, caster: caster)
        state.spend(due)
        return true
    }

    /// Gives back what a charge took. A concentration spell keeps what it cost.
    func giveBack(_ state: SpellCastState, to caster: ActorValueHolder) {
        guard
            state.phase == .charging || state.phase == .ready, state.magickaSpent > 0,
            let spell = state.spell.flatMap(castable)
        else { return }
        guard spell.isStaff else {
            values.restore(
                at: SpellHitApplication.magickaActorValue, by: state.magickaSpent, on: caster
            )
            return
        }
        staffs?.returnStaffCharge(state.magickaSpent, of: spell, on: caster)
    }
}
