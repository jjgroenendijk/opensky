// One spell, scroll, staff, shout, or potion an NPC fighter could use, with everything the
// choice needs of it (docs/skyrim/combat/magic-choice.md).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface

/// The hands a magic item can go in.
nonisolated public enum CombatMagicSlots: Equatable, Sendable {
    case fixed(CombatEquipmentSlots)
    /// One entry for each hand.
    case eitherHand
}

/// A magic item, resolved by the session for one choice.
nonisolated public struct CombatMagicItem: Equatable, Sendable {
    public let item: CombatEquipmentItem
    /// The spell whose effects it casts: the enchantment of a staff, the scroll itself, or the
    /// spell of a shout's word.
    public let spell: ReferenceKey
    public let slots: CombatMagicSlots
    public let use: CombatMagicUse
    /// The game's rating of its effects, before the style and the range.
    public var rating: Float
    /// Nil works at any distance.
    public var range: CombatEquipmentRange?
    /// The `Magicka` or the staff charge of one cast, or of one second of a held one.
    public var cost: Float = 0
    /// Nil has no limit.
    public var copies: Int?
    /// The slots that hold it now.
    public var heldIn: CombatEquipmentSlots = []
    public var isConcentration = false
    public var chargeSeconds: Float = 0
    /// The same spell runs on its receiver already.
    public var isActive = false
    /// The conditions of the deciding effect pass, and what its archetype asks of the target:
    /// for a reanimation, a body in reach that it can raise.
    public var conditionsPass = true
    /// The dead body that a reanimation raises.
    public var corpse: ReferenceKey?
    /// The weapon a bound weapon spell makes, its score as a plain weapon, and its reach.
    public var boundWeapon: CombatCarriedWeapon?
    var boundScore: Float = 0
    var boundReach: Float = 0
    /// The seconds a Script effect asks for before the next one.
    public var scriptDelay: Float?
    /// The effect that gives the item its use.
    var deciding: CombatDecidingEffect?
    /// What one use gives back, or one second of a held one, of the value it restores.
    public var restores: Float = 0
    /// The form ID in the load order, which decides between equal scores.
    public var order: UInt32 = 0

    public init(
        item: CombatEquipmentItem, spell: ReferenceKey, slots: CombatMagicSlots,
        use: CombatMagicUse, rating: Float
    ) {
        self.item = item
        self.spell = spell
        self.slots = slots
        self.use = use
        self.rating = rating
    }

    var isStaff: Bool {
        if case .staff = item { true } else { false }
    }

    /// The spell goes to its caster and not to the combat target.
    public var targetsSelf = false
    /// Its delivery is Aimed or Target Actor: the range, the aim, and the path count.
    public var needsAim = false

    /// What a use takes from the budget: a held spell counts for its shortest cast.
    var budgetCost: Float {
        isConcentration ? cost * use.kind.minimumCastSeconds : cost
    }
}

/// The deciding effect of an item. Two of them are the same when their records are.
nonisolated struct CombatDecidingEffect: Equatable, Sendable {
    let effect: ResolvedSpellEffect

    static func == (first: Self, second: Self) -> Bool {
        first.effect.item == second.effect.item
    }
}

/// The staff charge and `Magicka` a fighter pays from, and its magic items.
nonisolated public struct CombatMagicFacts: Equatable, Sendable {
    public var items: [CombatMagicItem] = []
    public var magicka: Float = 0
    public var magickaMaximum: Float = 0
    /// Per second.
    public var magickaRegeneration: Float = 0
    /// The charge left on the staff in each hand.
    public var staffCharge: [SpellHand: Float] = [:]
    /// Raised from the dead, so it raises nobody itself.
    public var isReanimated = false

    public init() {}

    var magickaShare: Float {
        magickaMaximum > 0 ? magicka / magickaMaximum : 0
    }
}

nonisolated extension CombatEquipmentSlots {
    public init(_ hand: SpellHand) {
        self = hand == .left ? .leftHand : .rightHand
    }
}

/// The distances of a magic item (docs/skyrim/combat/magic-choice.md#ranges).
nonisolated public enum CombatMagicRange {
    /// The range of an item aimed at the target actor or at a place.
    public static let placed = CombatEquipmentRange(minimum: 0, maximum: 4096, best: 3072)

    /// The range of an aimed item whose projectile flies `reach` units on a straight line, or
    /// that far in an arc.
    public static func aimed(reach: Float, blastRadius: Float) -> CombatEquipmentRange {
        let shot = NPCArcheryRange(
            style: .neutral, radius: 0, ballisticRange: reach, blastRadius: blastRadius
        )
        return .ranged(minimum: shot.minimum, maximum: shot.longest)
    }
}
