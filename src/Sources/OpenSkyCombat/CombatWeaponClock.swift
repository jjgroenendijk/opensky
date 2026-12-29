// When an NPC fighter chooses its equipment again, and how long a choice stays
// (docs/skyrim/combat/equipment.md#when-it-chooses).

/// When an NPC fighter chooses again, and the sets of its last choice.
nonisolated public struct CombatWeaponClock: Equatable, Sendable {
    /// The fighter chooses again this often.
    public static let chooseSeconds: Float = 1
    /// A chosen weapon, staff, torch, or shield keeps its hand at least this long.
    public static let holdSeconds: Float = 5
    /// The same for a spell and a shout. A scroll and a potion have no such time.
    public static let spellHoldSeconds: Float = 3

    /// The first update chooses at once.
    var untilChoice: Float = 0
    /// Since the item of each hand was chosen. What the actor loaded with may change at once.
    var rightHeld: Float = .infinity
    var leftHeld: Float = .infinity
    /// How long the item of each hand keeps it.
    var rightHold = holdSeconds
    var leftHold = holdSeconds
    /// Since the shout was chosen.
    var shoutHeld: Float = .infinity
    /// What the last choice found, which guides the movement.
    var sets: CombatEquipmentSets?
    /// The bow or crossbow in hand after the last choice.
    var bow: CombatCarriedWeapon?
    /// The race lists its left hand slot before its right one.
    var leftHandFirst = false
    /// The best attack of the last choice, at the distance it was made for.
    var bestAttack: CombatEquipmentEntry?
    /// The best score of an attack it carries, before the distance terms. Nil before the first
    /// choice.
    var bestPlainAttack: Float?
    /// False when no attack of the last choice strikes past the target's unreachable mark.
    var reachesTarget = true
    /// The last choice fights with bare hands.
    var fightsBareHanded = false

    /// One step. True when a choice is due.
    mutating func advance(by seconds: Float) -> Bool {
        rightHeld += seconds
        leftHeld += seconds
        shoutHeld += seconds
        untilChoice -= seconds
        guard untilChoice <= 0 else { return false }
        untilChoice = Self.chooseSeconds
        return true
    }

    /// What the fighter carries changed, so the next step chooses again.
    mutating func noteNewItem() {
        untilChoice = 0
    }

    /// The hands whose item may be replaced.
    var freeHands: CombatEquipmentSlots {
        var hands: CombatEquipmentSlots = []
        if rightHeld >= rightHold {
            hands.insert(.rightHand)
        }
        if leftHeld >= leftHold {
            hands.insert(.leftHand)
        }
        return hands
    }

    /// `hold` tells how long the new item of a hand keeps it.
    mutating func noteChange(
        of hands: CombatEquipmentSlots, hold: (CombatEquipmentSlots) -> Float = { _ in holdSeconds }
    ) {
        if hands.contains(.rightHand) {
            rightHeld = 0
            rightHold = hold(.rightHand)
        }
        if hands.contains(.leftHand) {
            leftHeld = 0
            leftHold = hold(.leftHand)
        }
    }

    /// How long `item` keeps its slot.
    static func holdSeconds(of item: CombatEquipmentItem?) -> Float {
        switch item {
        case .spell, .shout: spellHoldSeconds
        case .scroll, .potion: 0
        default: holdSeconds
        }
    }
}
