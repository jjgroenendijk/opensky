// When an NPC fighter chooses its equipment again, and how long a choice stays
// (docs/skyrim/combat/equipment.md#when-it-chooses).

/// When an NPC fighter chooses again, and the set it waits to take in hand.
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
    /// The set to equip once the held weapons are put away.
    public internal(set) var pending: CombatHeldSet?
    /// The set the fighter would hold at any distance. It guides the movement.
    var ideal: [CombatEquipmentEntry] = []
    /// The target's longest attack range at the last choice.
    var targetRange: Float = 0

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
