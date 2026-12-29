// When an NPC fighter chooses its equipment again, and how long a choice stays
// (docs/skyrim/combat/equipment.md#when-it-chooses).

/// When an NPC fighter chooses again, and the sets of its last choice.
nonisolated public struct CombatWeaponClock: Equatable, Sendable {
    /// The fighter chooses again this often.
    public static let chooseSeconds: Float = 1
    /// A chosen weapon or shield keeps its hand at least this long.
    public static let holdSeconds: Float = 5

    /// The first update chooses at once.
    var untilChoice: Float = 0
    /// Since the item of each hand was chosen. What the actor loaded with may change at once.
    var rightHeld: Float = .infinity
    var leftHeld: Float = .infinity
    /// What the last choice found, which guides the movement.
    var sets: CombatEquipmentSets?
    /// The bow or crossbow in hand after the last choice.
    var bow: CombatCarriedWeapon?
    /// The race lists its left hand slot before its right one.
    var leftHandFirst = false

    /// One step. True when a choice is due.
    mutating func advance(by seconds: Float) -> Bool {
        rightHeld += seconds
        leftHeld += seconds
        untilChoice -= seconds
        guard untilChoice <= 0 else { return false }
        untilChoice = Self.chooseSeconds
        return true
    }

    /// The hands whose item may be replaced.
    var freeHands: CombatEquipmentSlots {
        var hands: CombatEquipmentSlots = []
        if rightHeld >= Self.holdSeconds {
            hands.insert(.rightHand)
        }
        if leftHeld >= Self.holdSeconds {
            hands.insert(.leftHand)
        }
        return hands
    }

    mutating func noteChange(of hands: CombatEquipmentSlots) {
        if hands.contains(.rightHand) {
            rightHeld = 0
        }
        if hands.contains(.leftHand) {
            leftHeld = 0
        }
    }
}
