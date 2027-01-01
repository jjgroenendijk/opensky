// Dual casting: the same spell begun in both hands at once casts one stronger spell.
// The player needs the school's dual casting perk, which `Can Dual Cast Spell`
// decides. See docs/skyrim/magic/spellcasting.md#dual-casting.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension SpellHand {
    public var other: SpellHand {
        self == .left ? .right : .left
    }
}

extension CasterRuntime {
    /// How long after the first hand the second may begin and still join it
    /// (docs/skyrim/magic/casting-graph.md, A dual cast).
    static let dualCastWindowSeconds: Float = 0.05

    /// Starts one dual cast of the spell that both hands of an NPC hold. The left hand leads,
    /// and no perk is asked for (docs/skyrim/combat/npc-casting.md#dual-casting).
    @discardableResult
    public func beginDual(on caster: ActorValueHolder) -> SpellCastOutcome {
        let hand = SpellHand.left
        let readied = spellbook.state(of: caster)
        guard
            let key = readied.spell(in: hand), readied.spell(in: hand.other) == key,
            SpellHand.allCases.allSatisfy({ staffs?.staffSpell(in: $0, of: caster) == nil }),
            let spell = castable(key), spell.isDualCastable
        else { return record(hand, on: caster, .failed(.noSpellReadied(hand))) }
        if let refusal = refusal(for: spell, key: key, caster: caster) {
            return record(hand, on: caster, .failed(refusal))
        }
        let cost = castCost(of: spell, dual: true, caster: caster)
        let available = pool(for: spell, caster: caster)
        guard cost <= available else {
            return record(hand, on: caster, .failed(
                .shortfall(isStaff: false, cost: cost, available: available)
            ))
        }
        let waits = waitsForBeginCast(caster.key)
        for role in [DualCastRole.lead, .partner] {
            var state = SpellCastState()
            state.beginCharge(key)
            state.joinDualCast(as: role)
            if waits {
                state.awaitBeginCast()
            }
            casts[slot(role == .lead ? hand : hand.other, caster)] = state
        }
        tally.noteDualCast()
        let charge = chargeTime(of: spell, dual: true)
        guard charge <= 0, !waits else {
            return record(hand, on: caster, .charging(spell: key, chargeTime: charge))
        }
        return record(hand, on: caster, finishCharge(hand, spell: spell, caster: caster))
    }

    /// Joins `hand` to a young cast of the same spell in the other hand of the player. Returns
    /// false when the two stay single casts.
    func joinDualCast(
        _ hand: SpellHand, spell: ResolvedSpell, caster: ActorValueHolder
    ) -> Bool {
        var lead = state(of: hand.other, on: caster.key)
        guard
            caster.key == .player, lead.spell == spell.key, !lead.isDualCast, lead.phase.isCasting,
            lead.age <= Self.dualCastWindowSeconds + SpellCastState.secondTolerance,
            canDualCast(spell, caster: caster),
            castCost(of: spell, dual: true, caster: caster) <= values.current(of: caster).magicka
        else { return false }
        lead.joinDualCast(as: .lead)
        casts[slot(hand.other, caster)] = lead
        var partner = SpellCastState()
        partner.beginCharge(spell.key)
        partner.joinDualCast(as: .partner)
        casts[slot(hand, caster)] = partner
        tally.noteDualCast()
        return true
    }

    /// Whether the other hand may still join `hand`'s young single cast: it holds the same
    /// spell, casts nothing, and a perk allows the dual cast.
    func awaitsDualPartner(_ hand: SpellHand, on caster: ActorValueHolder) -> Bool {
        let lead = state(of: hand, on: caster.key)
        guard
            lead.phase.isCasting, !lead.isDualCast,
            lead.age <= Self.dualCastWindowSeconds,
            !state(of: hand.other, on: caster.key).phase.isCasting,
            let key = lead.spell, spellbook.state(of: caster).spell(in: hand.other) == key,
            let spell = castable(key), !spell.isStaff
        else { return false }
        return canDualCast(spell, caster: caster)
    }

    /// Whether a press of `hand` could become a dual cast: no cast runs, both hands hold one
    /// spell and no staff, and a perk allows it.
    func mayBecomeDualCast(_ hand: SpellHand, on caster: ActorValueHolder) -> Bool {
        let readied = spellbook.state(of: caster)
        guard
            !isCasting(caster.key),
            let key = readied.spell(in: hand), readied.spell(in: hand.other) == key,
            SpellHand.allCases.allSatisfy({ staffs?.staffSpell(in: $0, of: caster) == nil }),
            let spell = castable(key)
        else { return false }
        return canDualCast(spell, caster: caster)
    }

    /// The hand that runs `hand`'s cast: the other hand for a dual partner.
    func leadHand(of hand: SpellHand, on caster: ReferenceKey) -> SpellHand {
        state(of: hand, on: caster).dualRole == .partner ? hand.other : hand
    }

    /// Ends the partner of a dual cast whose lead in `hand` just ended.
    func endDualPartner(of hand: SpellHand, lead: SpellCastState, caster: ActorValueHolder) {
        guard lead.dualRole == .lead else { return }
        casts[slot(hand.other, caster)] = SpellCastState()
    }

    var costRules: SpellCostRules {
        SpellCostRules(values: values, spellbook: spellbook, settings: costSettings)
    }

    func chargeTime(of spell: ResolvedSpell, dual: Bool) -> Float {
        costRules.chargeTime(of: spell, dual: dual)
    }

    func canDualCast(_ spell: ResolvedSpell, caster: ActorValueHolder) -> Bool {
        costRules.canDualCast(spell, caster: caster, perks: &perks)
    }

    /// The cost of one cast or one second of `spell`, dual or single.
    func castCost(of spell: ResolvedSpell, dual: Bool, caster: ActorValueHolder) -> Float {
        costRules.castCost(of: spell, dual: dual, caster: caster, perks: &perks)
    }

    /// What casting `spell` costs `caster` right now, in magicka.
    func cost(of spell: ResolvedSpell, caster: ActorValueHolder) -> Float {
        costRules.cost(of: spell, caster: caster, perks: &perks)
    }

    public func dualCastEntries(of spell: ResolvedSpell) -> [MagicItemEffect] {
        costRules.dualCastEntries(of: spell)
    }
}
