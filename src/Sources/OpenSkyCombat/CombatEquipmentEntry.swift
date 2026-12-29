// One entry of the list an NPC fighter chooses its equipment from
// (docs/skyrim/combat/equipment.md#which-items-it-lists).

public import OpenSkyFormatsESM

/// The slots an entry takes at the same time.
nonisolated public struct CombatEquipmentSlots: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let rightHand = Self(rawValue: 1 << 0)
    public static let leftHand = Self(rawValue: 1 << 1)
    public static let voice = Self(rawValue: 1 << 2)
    public static let potion = Self(rawValue: 1 << 3)
    public static let bothHands: Self = [.rightHand, .leftHand]
}

/// What an entry is for. The passes go over the classes in a fixed order
/// (docs/skyrim/combat/equipment.md#classes-and-passes).
nonisolated public enum CombatEquipmentClass: Equatable, Sendable {
    case restore
    case longWard
    case longEffect
    case attack
    /// A shield, a torch, or a ward shorter than 30 s.
    case protection
    case shortEffect
    case emptyHandBlock
}

/// The distances an entry works at, without the two bodies' radii.
nonisolated public struct CombatEquipmentRange: Equatable, Sendable {
    public var minimum: Float
    public var maximum: Float
    public var best: Float
    /// The entry counts as out of reach only this far past `maximum`.
    public var slack: Float

    public init(minimum: Float, maximum: Float, best: Float, slack: Float = 0) {
        self.minimum = minimum
        self.maximum = maximum
        self.best = best
        self.slack = slack
    }

    /// `fCombatRangedDistance`: an entry that reaches further counts as ranged.
    static let rangedDistance: Float = 1024
    /// A melee weapon works this far past its swing reach.
    static let meleeSlack: Float = 256
    static let meleeBestShare: Float = 0.75

    /// A melee weapon, a shield, or a torch.
    static func melee(reach: Float) -> Self {
        Self(
            minimum: 0, maximum: reach, best: meleeBestShare * reach, slack: meleeSlack
        )
    }

    /// A bow, spell, staff, or shout between two distances.
    static func ranged(minimum: Float, maximum: Float) -> Self {
        Self(
            minimum: minimum, maximum: maximum,
            best: minimum + meleeBestShare * (maximum - minimum)
        )
    }
}

/// The slots of the bare hands, from the race's `UNES` slot.
nonisolated public enum CombatUnarmedSlots: Equatable, Sendable {
    case fixed(CombatEquipmentSlots)
    /// One entry for each hand.
    case eitherHand
}

/// What a use of an entry is paid from.
nonisolated public enum CombatEquipmentResource: Hashable, Sendable {
    case magicka
    /// The charge of the staff in one hand.
    case staffCharge(CombatEquipmentSlots)
}

nonisolated public struct CombatEquipmentCost: Equatable, Sendable {
    public let resource: CombatEquipmentResource
    public let amount: Float

    public init(resource: CombatEquipmentResource, amount: Float) {
        self.resource = resource
        self.amount = amount
    }
}

/// How much of a resource is left, and how much comes back each second.
nonisolated public struct CombatEquipmentBudget: Equatable, Sendable {
    public var amount: Float
    public var regeneration: Float

    public init(amount: Float, regeneration: Float = 0) {
        self.amount = amount
        self.regeneration = regeneration
    }
}

/// The thing an entry puts in its slots.
nonisolated public enum CombatEquipmentItem: Hashable, Sendable {
    case weapon(FormID)
    case staff(FormID)
    case shield(FormID)
    case torch(FormID)
    case spell(ReferenceKey)
    case shout(ReferenceKey)
    case scroll(FormID)
    case potion(FormID)
    case unarmed
    case emptyHandBlock
}

/// One kind of item in one slot, with its score before the distance terms.
nonisolated public struct CombatEquipmentEntry: Equatable, Sendable {
    public let item: CombatEquipmentItem
    public let slots: CombatEquipmentSlots
    public let itemClass: CombatEquipmentClass
    public var score: Float
    /// Nil works at any distance.
    public var range: CombatEquipmentRange?
    /// Nil costs nothing.
    public var cost: CombatEquipmentCost?
    /// How often the item can be taken; nil has no limit.
    public var copies: Int?
    public var isEquipped: Bool
    /// A melee weapon that is no dagger and no fist: it can block with the left hand empty.
    public var blocksAlone = false
    /// A melee weapon or bare hands.
    public var isMelee = false
    /// The form ID in the load order. The higher one comes first when scores are equal.
    public var order: UInt32

    public init(
        item: CombatEquipmentItem, slots: CombatEquipmentSlots, itemClass: CombatEquipmentClass,
        score: Float, order: UInt32 = 0
    ) {
        self.item = item
        self.slots = slots
        self.itemClass = itemClass
        self.score = score
        self.order = order
        isEquipped = false
    }

    func reaching(_ reach: Float) -> Self {
        var entry = self
        entry.range = .melee(reach: reach)
        return entry
    }

    /// The left copy of a melee weapon scores this much less, so the right hand wins.
    static let leftMeleePenalty: Float = 0.01

    /// One copy for each hand, as an item with the `EitherHand` slot gets. A melee weapon's
    /// left copy loses `leftMeleePenalty`.
    static func eitherHand(_ entry: Self, isMelee: Bool, heldIn: CombatEquipmentSlots) -> [Self] {
        [CombatEquipmentSlots.leftHand, .rightHand].map { hand in
            var copy = Self(
                item: entry.item, slots: hand, itemClass: entry.itemClass,
                score: entry.score - (isMelee && hand == .leftHand ? leftMeleePenalty : 0),
                order: entry.order
            )
            copy.range = entry.range
            copy.cost = entry.cost
            copy.copies = entry.copies
            copy.blocksAlone = entry.blocksAlone
            copy.isMelee = entry.isMelee
            copy.isEquipped = heldIn.contains(hand)
            return copy
        }
    }
}
