// When each hand of a fighter rolls its attack chance again. Each hand has its own wait.
// See docs/skyrim/combat/blocking.md#loops-that-run-together.

import OpenSkyCombatInterface
import OpenSkyMagicInterface

nonisolated struct CombatHandRolls: Equatable, Sendable {
    private(set) var right: Float = 0
    private(set) var left: Float = 0

    mutating func tick(_ seconds: Float) {
        right = max(0, right - seconds)
        left = max(0, left - seconds)
    }

    func isDue(_ hand: MeleeStrikeHand) -> Bool {
        (hand == .left ? left : right) <= 0
    }

    mutating func wait(_ seconds: Float, for hand: MeleeStrikeHand) {
        if hand == .left {
            left = seconds
        } else {
            right = seconds
        }
    }
}

nonisolated extension CombatBehaviorInputs {
    /// The hands that run an attack loop, in the order of the race's slots. A hand with magic
    /// runs none, and a bare hand beside one only when bare hands were chosen.
    var attackHands: [MeleeStrikeHand] {
        let hands: [MeleeStrikeHand] = leftHandFirst ? [.left, .right] : [.right, .left]
        return hands.filter { hand in
            hand == .left
                ? holdsLeftWeapon && !castingHands.contains(.left)
                : !castingHands.contains(.right)
                && (holdsWeapon || fightsBareHanded || castingHands.isEmpty && !holdsLeftWeapon)
        }
    }
}
