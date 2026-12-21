// The weapon an NPC equips from the items it holds, on top of its outfit: the best of each
// animation type, then the best of those. A bow or crossbow brings its ammunition.
// See docs/skyrim/items/inventory-equipment.md#the-weapon-pick.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One held item, as the gear routine weighs it for one actor.
nonisolated public struct HeldGear: Equatable, Sendable {
    public let id: FormID
    /// An armour's rating for this actor. Nil uses the record's rating.
    public var armourScore: Float?
    /// The value the inventory shows. Nil uses the record's value.
    public var goldValue: Int32?
    /// The factor the actor's skill puts on a weapon's damage.
    public var skillFactor: Float = 1
    /// False for an item of the actor's own base container.
    public var isGiven = false

    public init(_ id: FormID) {
        self.id = id
    }
}

/// How much a combat style favours each kind of weapon: CSTY `CSGD` Equipment Score
/// Mults, which multiply a weapon's damage (Creation Kit wiki "Combat Style").
nonisolated public struct WeaponPreference: Equatable, Sendable {
    /// An actor with no style of its own.
    static let even = WeaponPreference(melee: 1, ranged: 1)

    public let melee: Float
    public let ranged: Float

    public init(melee: Float, ranged: Float) {
        self.melee = melee
        self.ranged = ranged
    }

    /// A multiplier the record leaves out counts as 1.
    public init(style: CombatStyle) {
        self.init(
            melee: style.value(.meleeScoreMultiplier) ?? 1,
            ranged: style.value(.rangedScoreMultiplier) ?? 1
        )
    }

    /// A ranged weapon's speed counts at this share of a melee weapon's.
    static let rangedSpeedFactor: Float = 0.2

    /// `fCombatBoundWeaponDPSBonus`, which the masters leave at the program's value: an NPC
    /// always picks a bound weapon it carries.
    static let boundWeaponBonus: Float = 100_000

    /// Damage with the skill, times speed, a bow or crossbow at a fifth, times the style's
    /// weight. The temper does not count.
    func score(_ item: EquippableItem, skillFactor: Float = 1) -> Float {
        let base = item.rating * skillFactor * item.speed
        let weighted = item.animationType == .bow || item.animationType == .crossbow
            ? base * Self.rangedSpeedFactor * ranged
            : base * melee
        return item.weaponFlags.contains(.boundWeapon) ? weighted + Self.boundWeaponBonus : weighted
    }
}

nonisolated extension EquipmentCatalog {
    /// The weapon an NPC equips from `held` beside `worn`, in pick order: one weapon that
    /// fits the free hands, a second one for a race that dual wields, and its ammunition.
    public func weaponPicks(
        worn: [FormID], held: [HeldGear], preference: WeaponPreference? = nil,
        rule: RaceWeaponRule = .any
    ) -> [FormID] {
        let taken = worn.reduce(EquipmentOccupancy.none) { $0.union(occupancy(of: $1)) }
        let candidates = candidates(held, excluding: Set(worn)).filter { rule.allows($0.item) }
        let fitting = candidates.filter {
            $0.item.isWeapon && !$0.item.occupancy.conflicts(with: taken)
        }
        guard let weapon = Self.bestWeapon(fitting, preference: preference ?? .even)
        else { return [] }
        var picks = [weapon.gear.id]
        if
            rule.dualWields, !taken.hands.contains(.leftHand), Self.isOneHandedMelee(weapon.item),
            let second = Self.bestWeapon(
                fitting.filter {
                    $0.gear.id != weapon.gear.id && Self.isOneHandedMelee($0.item)
                },
                preference: preference ?? .even
            )
        {
            picks.append(second.gear.id)
        }
        // Every kind of ammunition scores the same, so the first matching one is worn.
        if
            Self.isRanged(weapon.item.animationType),
            let ammunition = candidates.first(where: {
                $0.item.occupancy.ammunition && $0.item.animationType == weapon.item.animationType
            })
        {
            picks.append(ammunition.gear.id)
        }
        return picks
    }

    struct GearCandidate {
        let gear: HeldGear
        let item: EquippableItem

        var goldValue: Int32 {
            gear.goldValue ?? item.goldValue
        }
    }

    /// Each equippable held item once: the actor's own first, then what it was given.
    func candidates(
        _ held: [HeldGear], excluding worn: Set<FormID> = []
    ) -> [GearCandidate] {
        var seen = worn
        return (held.filter { !$0.isGiven } + held.filter(\.isGiven)).compactMap { gear in
            guard
                seen.insert(gear.id).inserted, let entry = item(gear.id), !entry.occupancy.isEmpty
            else { return nil }
            return GearCandidate(gear: gear, item: entry)
        }
    }

    /// The best of each animation type, then the best of those. A tie goes to the lower
    /// type, but a two-handed axe takes the place of an equal two-handed sword.
    private static func bestWeapon(
        _ candidates: [GearCandidate], preference: WeaponPreference
    ) -> GearCandidate? {
        var best: [Weapon.AnimationType: (weapon: GearCandidate, score: Float)] = [:]
        for candidate in candidates {
            guard let type = candidate.item.animationType, isPickable(candidate.item)
            else { continue }
            let score = preference.score(candidate.item, skillFactor: candidate.gear.skillFactor)
            guard score > 0 else { continue }
            if let current = best[type] {
                let winsTie = !candidate.gear.isGiven && score == current.score
                    && candidate.goldValue > current.weapon.goldValue
                guard score > current.score || winsTie else { continue }
            }
            best[type] = (candidate, score)
        }
        if let sword = best[.twoHandSword], let axe = best[.twoHandAxe] {
            best[sword.score > axe.score ? .twoHandAxe : .twoHandSword] = nil
        }
        let ordered = best.sorted { $0.key.rawValue < $1.key.rawValue }.map(\.value)
        return ordered.reduce(nil as (weapon: GearCandidate, score: Float)?) { top, next in
            guard let top, next.score <= top.score else { return next }
            return top
        }?.weapon
    }

    /// No staff, no hand to hand, nothing only the player uses, and nothing flagged as not
    /// used in normal combat (docs/skyrim/formats/item-records.md#weap).
    private static func isPickable(_ item: EquippableItem) -> Bool {
        item.animationType != .other && item.animationType != .staff
            && item.weaponFlags.isDisjoint(with: [.playerOnly, .notUsedInNormalCombat])
    }

    /// A one-handed sword, dagger, axe, or mace: what a dual-wield race may hold left.
    private static func isOneHandedMelee(_ item: EquippableItem) -> Bool {
        guard let type = item.animationType else { return false }
        return (1 ... 4).contains(type.rawValue)
    }

    private static func isRanged(_ type: Weapon.AnimationType?) -> Bool {
        type == .bow || type == .crossbow
    }
}

nonisolated extension EquipmentOccupancy {
    /// Both items' slots and hands together.
    public func union(_ other: Self) -> Self {
        EquipmentOccupancy(
            slots: slots.union(other.slots),
            hands: hands.union(other.hands),
            ammunition: ammunition || other.ammunition
        )
    }
}

nonisolated extension EquippableItem {
    /// Armour, a shield included: not a weapon, and not ammunition.
    var isWornArmour: Bool {
        !isWeapon && !occupancy.ammunition
    }
}
