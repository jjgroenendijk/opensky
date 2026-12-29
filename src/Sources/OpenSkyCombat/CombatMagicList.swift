// The entries that magic items add to a fighter's list, and what pays for them
// (docs/skyrim/combat/magic-choice.md).

import OpenSkyMagicInterface

nonisolated enum CombatMagicList {
    /// `fCombatInventoryRangedScoreMult`, for an item that reaches past `rangedDistance`.
    static let rangedFactor: Float = 2

    /// The entries of the items that pass the test of their kind, before the distance terms.
    static func entries(
        of facts: CombatMagicFacts, style: CombatStyleTuning,
        passes: (CombatMagicItem) -> Bool
    ) -> [CombatEquipmentEntry] {
        facts.items.filter { isListed($0, of: facts) && passes($0) }
            .flatMap { entries(of: $0, style: style) }
    }

    /// A spell costs at most the greatest `Magicka` of its caster.
    static func isListed(_ item: CombatMagicItem, of facts: CombatMagicFacts) -> Bool {
        guard case .spell = item.item else { return true }
        return item.budgetCost <= facts.magickaMaximum
    }

    static func entries(
        of item: CombatMagicItem, style: CombatStyleTuning
    ) -> [CombatEquipmentEntry] {
        let slots: CombatEquipmentSlots = switch item.slots {
        case let .fixed(slots): slots
        case .eitherHand: .rightHand
        }
        var entry = CombatEquipmentEntry(
            item: item.item, slots: slots, itemClass: item.use.kind
                .itemClass(duration: item.isConcentration ? 0 : item.use.duration),
            score: score(of: item, style: style), order: item.order
        )
        entry.range = item.range
        entry.copies = item.copies
        entry.isEquipped = !item.heldIn.isEmpty
        entry.cost = cost(of: item, in: slots)
        guard item.slots == .eitherHand else { return [entry] }
        return CombatEquipmentEntry.eitherHand(entry, isMelee: false, heldIn: item.heldIn)
            .map { copy in
                var copy = copy
                copy.cost = cost(of: item, in: copy.slots)
                return copy
            }
    }

    static func score(of item: CombatMagicItem, style: CombatStyleTuning) -> Float {
        let weight = switch item.item {
        case .spell: style.magicScoreMultiplier
        case .staff: style.staffScoreMultiplier
        case .shout: style.shoutScoreMultiplier
        default: Float(1)
        }
        let isFar = (item.range?.maximum ?? 0) > CombatEquipmentRange.rangedDistance
        let score = item.rating * (weight.isFinite ? max(0, weight) : 1)
            * (isFar ? rangedFactor : 1)
        return score.isFinite ? score : 0
    }

    /// A staff that is not held has no limit, so it has no cost here.
    private static func cost(
        of item: CombatMagicItem, in slots: CombatEquipmentSlots
    ) -> CombatEquipmentCost? {
        switch item.item {
        case .spell:
            return CombatEquipmentCost(resource: .magicka, amount: item.budgetCost)
        case .staff:
            guard let hand = payingHand(of: item, in: slots) else { return nil }
            return CombatEquipmentCost(resource: .staffCharge(hand), amount: item.budgetCost)
        default:
            return nil
        }
    }

    /// The hand whose staff pays for `item` in `slots`. The only copy pays from the hand that
    /// holds it, whichever hand it is asked for.
    private static func payingHand(
        of item: CombatMagicItem, in slots: CombatEquipmentSlots
    ) -> CombatEquipmentSlots? {
        let held = item.heldIn.intersection(slots)
        let paying = held.isEmpty && item.copies == 1 ? item.heldIn : held
        return paying.isEmpty ? nil : paying.contains(.rightHand) ? .rightHand : .leftHand
    }

    /// What pays for the entries.
    static func budgets(of facts: CombatMagicFacts) -> CombatEquipmentChoice.Budgets {
        var budgets: CombatEquipmentChoice.Budgets = [
            .magicka: CombatEquipmentBudget(
                amount: facts.magicka, regeneration: facts.magickaRegeneration
            )
        ]
        for (hand, charge) in facts.staffCharge {
            budgets[.staffCharge(CombatEquipmentSlots(hand))] = CombatEquipmentBudget(
                amount: charge
            )
        }
        return budgets
    }
}
