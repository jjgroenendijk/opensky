// The list an NPC fighter chooses its equipment from, built from what it carries, as pure
// rules (docs/skyrim/combat/equipment.md#which-items-it-lists).

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyInventoryInterface

/// One kind of weapon an NPC fighter carries.
nonisolated public struct CombatCarriedWeapon: Equatable, Sendable {
    public let item: FormID
    public let profile: MeleeWeaponProfile
    public let flags: Weapon.MoreFlags
    /// The hands that hold it now.
    public var heldIn: CombatEquipmentSlots
    /// The gold value, which decides a tie outside a fight.
    public let value: Int64
    public var count = 1
    /// What the actor's weapon skill makes of the damage, and its damage bonus.
    public var skillMultiplier: Float = 1
    public var damageBonus: Float = 0
    /// How far its arrow flies.
    public var ballisticRange: Float = .infinity
    /// The radius of its arrow's explosion, or 0.
    public var blastRadius: Float = 0

    public init(
        item: FormID, profile: MeleeWeaponProfile, flags: Weapon.MoreFlags, isEquipped: Bool,
        value: Int64 = 0
    ) {
        self.value = value
        self.item = item
        self.profile = profile
        self.flags = flags
        let hands: CombatEquipmentSlots = profile.handType.occupiesBothHands
            ? .bothHands : .rightHand
        heldIn = isEquipped ? hands : []
    }

    public var isEquipped: Bool {
        !heldIn.isEmpty
    }

    var isRanged: Bool {
        profile.handType == .bow || profile.handType == .crossbow
    }

    /// The damage this actor does with it at full health, with no perk and no tempering.
    var actorDamage: Float {
        profile.damage * skillMultiplier + damageBonus
    }
}

/// A shield an NPC fighter carries.
nonisolated public struct CombatCarriedShield: Equatable, Sendable {
    public let item: FormID
    /// The record's armour rating, 100 times the shown number.
    public let armourRating: Float
    public let isEquipped: Bool

    public init(item: FormID, armourRating: Float, isEquipped: Bool) {
        self.item = item
        self.armourRating = armourRating
        self.isEquipped = isEquipped
    }
}

/// What one NPC fighter could hold, and what its race and combat style allow.
nonisolated public struct CombatEquipmentFacts: Equatable, Sendable {
    public var weapons: [CombatCarriedWeapon]
    public var shields: [CombatCarriedShield]
    /// The torch in the left hand.
    public var heldTorch: FormID?
    /// The bare hands, when the race has a slot for them.
    public var unarmed: CombatCarriedWeapon?
    public var unarmedSlots = CombatUnarmedSlots.fixed(.bothHands)
    /// The race's `VNAM` has a melee type.
    public var allowsMelee = true
    /// The race and the combat style let a melee weapon go in either hand.
    public var dualWields = false
    /// The race lists its left hand slot before its right one.
    public var leftHandFirst = false
    public var blockSkill: Float = 0

    public init(weapons: [CombatCarriedWeapon] = [], shields: [CombatCarriedShield] = []) {
        self.weapons = weapons
        self.shields = shields
    }
}

/// What the entries of a list are measured with.
nonisolated struct CombatEquipmentMeasures {
    /// How far a melee weapon strikes.
    let reach: (MeleeWeaponProfile) -> Float
    /// The distances of a bow.
    let shot: (CombatCarriedWeapon) -> CombatEquipmentRange
}

nonisolated enum CombatEquipmentList {
    /// A bow or crossbow counts its speed at this share.
    static let rangedSpeedFactor: Float = 0.2
    /// Bare hands count this share when the race can hold a melee weapon.
    static let unarmedFactor: Float = 0.2
    /// `fCombatBoundWeaponDPSBonus`.
    static let boundWeaponBonus: Float = 100_000
    static let emptyHandBlockScore: Float = 1
    static let shieldRatingFactor: Float = 0.01
    static let blockFactor: Float = 0.01

    /// Damage times speed times the style's weight; 0 for a weapon kept out of normal combat.
    static func score(of weapon: CombatCarriedWeapon, style: CombatStyleTuning) -> Float {
        guard !weapon.flags.contains(.notUsedInNormalCombat) else { return 0 }
        let base = weapon.actorDamage * weapon.profile.speed
        let weighted = weapon.isRanged
            ? base * rangedSpeedFactor * finite(style.rangedScoreMultiplier)
            : base * finite(style.meleeScoreMultiplier)
        return weapon.flags.contains(.boundWeapon) ? weighted + boundWeaponBonus : weighted
    }

    /// Every entry of `facts`, before the distance terms.
    static func entries(
        of facts: CombatEquipmentFacts, style: CombatStyleTuning, flees: Bool,
        measures: CombatEquipmentMeasures
    ) -> [CombatEquipmentEntry] {
        var entries = facts.weapons.flatMap { weapon in
            weapon.isRanged
                ? [bow(weapon, style: style, range: measures.shot(weapon))]
                : melee(
                    weapon, score: score(of: weapon, style: style),
                    range: .melee(reach: measures.reach(weapon.profile)),
                    dualWields: facts.dualWields
                )
        }
        entries += bareHands(of: facts, style: style, measures: measures)
        let handReach = measures.reach(.unarmed)
        entries += facts.shields.map { shield in
            guarding(
                .shield(shield.item), order: shield.item, isEquipped: shield.isEquipped,
                score: shield.armourRating * shieldRatingFactor * facts.blockSkill * blockFactor
            ).reaching(handReach)
        }
        if let torch = facts.heldTorch, !flees {
            entries.append(guarding(
                .torch(torch), order: torch, isEquipped: true,
                score: facts.blockSkill * blockFactor
            ).reaching(handReach))
        }
        if facts.allowsMelee, !flees {
            entries.append(CombatEquipmentEntry(
                item: .emptyHandBlock, slots: .leftHand, itemClass: .emptyHandBlock,
                score: emptyHandBlockScore
            ))
        }
        return entries
    }

    private static func bareHands(
        of facts: CombatEquipmentFacts, style: CombatStyleTuning,
        measures: CombatEquipmentMeasures
    ) -> [CombatEquipmentEntry] {
        guard let unarmed = facts.unarmed else { return [] }
        let slots: CombatEquipmentSlots
        let splits: Bool
        switch facts.unarmedSlots {
        case let .fixed(hands):
            slots = hands
            splits = hands == .rightHand && facts.dualWields
        case .eitherHand:
            slots = .rightHand
            splits = true
        }
        let entry = CombatEquipmentEntry(
            item: .unarmed, slots: slots, itemClass: .attack,
            score: unarmed.actorDamage * unarmed.profile.speed
                * finite(style.unarmedScoreMultiplier) * (facts.allowsMelee ? unarmedFactor : 1),
            order: unarmed.item.rawValue
        ).reaching(measures.reach(unarmed.profile))
        return splits ? CombatEquipmentEntry.eitherHand(entry, isMelee: true, heldIn: []) : [entry]
    }

    private static func guarding(
        _ item: CombatEquipmentItem, order: FormID, isEquipped: Bool, score: Float
    ) -> CombatEquipmentEntry {
        var entry = CombatEquipmentEntry(
            item: item, slots: .leftHand, itemClass: .protection, score: score,
            order: order.rawValue
        )
        entry.isEquipped = isEquipped
        return entry
    }

    private static func bow(
        _ weapon: CombatCarriedWeapon, style: CombatStyleTuning, range: CombatEquipmentRange
    ) -> CombatEquipmentEntry {
        let isFar = range.maximum > CombatEquipmentRange.rangedDistance
        var entry = CombatEquipmentEntry(
            item: .weapon(weapon.item), slots: .bothHands, itemClass: .attack,
            score: score(of: weapon, style: style) * (isFar ? 2 : 1), order: weapon.item.rawValue
        )
        entry.range = range
        entry.copies = weapon.count
        entry.isEquipped = weapon.isEquipped
        return entry
    }

    /// One entry, or one for each hand when a one-handed weapon may go in either.
    private static func melee(
        _ weapon: CombatCarriedWeapon, score: Float, range: CombatEquipmentRange,
        dualWields: Bool
    ) -> [CombatEquipmentEntry] {
        let handType = weapon.profile.handType
        var entry = CombatEquipmentEntry(
            item: .weapon(weapon.item), slots: handType.occupiesBothHands ? .bothHands : .rightHand,
            itemClass: .attack, score: score, order: weapon.item.rawValue
        )
        entry.range = range
        entry.copies = weapon.count
        entry.isEquipped = weapon.isEquipped
        entry.blocksAlone = handType != .dagger && handType != .handToHand
        guard dualWields, !handType.occupiesBothHands else { return [entry] }
        return CombatEquipmentEntry.eitherHand(entry, isMelee: true, heldIn: weapon.heldIn)
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 1
    }
}

/// What each hand holds of a chosen set. Nil for an empty hand.
nonisolated public struct CombatHeldSet: Equatable, Sendable {
    public var right: FormID?
    public var left: FormID?

    public init(right: FormID? = nil, left: FormID? = nil) {
        self.right = right
        self.left = left
    }

    /// `held` with the chosen `entries` in hand. Bare hands and the block with an empty hand
    /// empty their hands; a hand nothing was chosen for keeps its item.
    init(_ entries: [CombatEquipmentEntry], over held: Self) {
        self = held
        var chosen: CombatEquipmentSlots = []
        for entry in entries where !entry.slots.isDisjoint(with: .bothHands) {
            if chosen.isEmpty, held.holdsOneItemInBothHands {
                self = Self()
            }
            chosen.formUnion(entry.slots)
            if entry.slots.contains(.rightHand) {
                right = entry.item.carriedItem
            }
            if entry.slots.contains(.leftHand) {
                left = entry.item.carriedItem
            }
        }
    }

    init(held facts: CombatEquipmentFacts) {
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
    }

    /// This set with only the hands of `free` taken from `chosen`. An item for both hands
    /// needs both of them free, now and after the change.
    func changing(_ free: CombatEquipmentSlots, to chosen: Self) -> Self {
        guard free != .bothHands else { return chosen }
        guard !holdsOneItemInBothHands, !chosen.holdsOneItemInBothHands else { return self }
        return Self(
            right: free.contains(.rightHand) ? chosen.right : right,
            left: free.contains(.leftHand) ? chosen.left : left
        )
    }

    /// This set with `weapon` in the right hand, or in both when it needs them. The left hand
    /// keeps its item, unless that was one for both hands.
    func taking(_ weapon: CombatCarriedWeapon) -> Self {
        if weapon.profile.handType.occupiesBothHands {
            return Self(right: weapon.item, left: weapon.item)
        }
        return Self(right: weapon.item, left: holdsOneItemInBothHands ? nil : left)
    }

    /// True for a bow, a two-handed weapon, and two copies of one weapon.
    private var holdsOneItemInBothHands: Bool {
        right != nil && right == left
    }

    func changedHands(from other: Self) -> CombatEquipmentSlots {
        var hands: CombatEquipmentSlots = []
        if right != other.right {
            hands.insert(.rightHand)
        }
        if left != other.left {
            hands.insert(.leftHand)
        }
        return hands
    }
}

nonisolated extension CombatEquipmentItem {
    /// The inventory item it takes, or nil.
    var carriedItem: FormID? {
        switch self {
        case let .weapon(item), let .staff(item), let .shield(item), let .torch(item): item
        default: nil
        }
    }
}
