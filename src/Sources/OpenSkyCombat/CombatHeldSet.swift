// What the two hands of a fighter hold after a choice of its equipment
// (docs/skyrim/combat/equipment.md#changing-what-is-held).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// What each hand holds of a chosen set. Nil for an empty hand.
nonisolated public struct CombatHeldSet: Equatable, Sendable {
    public var right: FormID?
    public var left: FormID?
    /// The spell or scroll readied in a hand, by its record.
    public var spells: [SpellHand: ReferenceKey] = [:]
    /// One spell takes both hands.
    public var spellTakesBothHands = false

    public init(right: FormID? = nil, left: FormID? = nil) {
        self.right = right
        self.left = left
    }

    /// `held` with the chosen `entries` in hand. Bare hands and the block with an empty hand
    /// empty their hands; a hand nothing was chosen for keeps its item.
    init(
        _ entries: [CombatEquipmentEntry], over held: Self, magic: [CombatMagicItem] = []
    ) {
        self = held
        var chosen: CombatEquipmentSlots = []
        for entry in entries where !entry.slots.isDisjoint(with: .bothHands) {
            if chosen.isEmpty, held.holdsOneItemInBothHands {
                self = Self()
            }
            chosen.formUnion(entry.slots)
            let spell = magic.first { $0.item == entry.item && !$0.isStaff }?.spell
            for hand in SpellHand.allCases where entry.slots.contains(CombatEquipmentSlots(hand)) {
                put(spell == nil ? entry.item.carriedItem : nil, spell: spell, in: hand)
            }
            if spell != nil {
                spellTakesBothHands = entry.slots.isSuperset(of: .bothHands)
            }
        }
    }

    init(held facts: CombatEquipmentFacts, magic: [CombatMagicItem] = []) {
        for weapon in facts.weapons {
            if weapon.heldIn.contains(.rightHand) {
                right = weapon.item
            }
            if weapon.heldIn.contains(.leftHand) {
                left = weapon.item
            }
        }
        if let shield = facts.shields.first(where: \.isEquipped) {
            left = shield.item
        } else if let torch = facts.heldTorch {
            left = torch
        }
        for item in magic {
            for hand in SpellHand.allCases
                where item.heldIn.contains(CombatEquipmentSlots(hand))
            {
                put(
                    item.item.carriedItem, spell: item.isStaff ? nil : item.spell, in: hand
                )
            }
            if !item.isStaff, item.heldIn == .bothHands, item.slots == .fixed(.bothHands) {
                spellTakesBothHands = true
            }
        }
    }

    private mutating func put(_ item: FormID?, spell: ReferenceKey?, in hand: SpellHand) {
        spells[hand] = spell
        if hand == .left {
            left = item
        } else {
            right = item
        }
    }

    /// Whether `item` is in `hand`.
    func holds(_ item: CombatMagicItem, in hand: SpellHand) -> Bool {
        guard item.isStaff else { return spells[hand] == item.spell }
        return item.item.carriedItem == (hand == .left ? left : right)
    }

    /// This set with only the hands of `free` taken from `chosen`. An item for both hands
    /// needs both of them free, now and after the change.
    func changing(_ free: CombatEquipmentSlots, to chosen: Self) -> Self {
        guard free != .bothHands else { return chosen }
        guard !holdsOneItemInBothHands, !chosen.holdsOneItemInBothHands else { return self }
        var changed = self
        if free.contains(.rightHand) {
            changed.put(chosen.right, spell: chosen.spells[.right], in: .right)
        }
        if free.contains(.leftHand) {
            changed.put(chosen.left, spell: chosen.spells[.left], in: .left)
        }
        return changed
    }

    /// This set with `weapon` in the right hand, or in both when it needs them. The left hand
    /// keeps its item, unless that was one for both hands.
    func taking(_ weapon: CombatCarriedWeapon) -> Self {
        if weapon.profile.handType.occupiesBothHands {
            return Self(right: weapon.item, left: weapon.item)
        }
        var set = holdsOneItemInBothHands ? Self() : self
        set.put(weapon.item, spell: nil, in: .right)
        return set
    }

    /// True for a bow, a two-handed weapon, two copies of one weapon, and a two-handed spell.
    private var holdsOneItemInBothHands: Bool {
        right != nil && right == left || spellTakesBothHands
    }

    func changedHands(from other: Self) -> CombatEquipmentSlots {
        var hands: CombatEquipmentSlots = []
        if right != other.right || spells[.right] != other.spells[.right] {
            hands.insert(.rightHand)
        }
        if left != other.left || spells[.left] != other.spells[.left] {
            hands.insert(.leftHand)
        }
        return hands
    }
}

nonisolated extension CombatEquipmentItem {
    /// The inventory item that the normal equip path puts in a hand, or nil.
    var carriedItem: FormID? {
        switch self {
        case let .weapon(item), let .staff(item), let .shield(item), let .torch(item): item
        default: nil
        }
    }
}
