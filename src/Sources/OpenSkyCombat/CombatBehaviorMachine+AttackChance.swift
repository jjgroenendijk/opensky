// When an actor in reach starts its next attack: a roll of its attack chance, repeated
// after a short wait. See docs/skyrim/formats/combat-style.md ("Attack and bash chances").

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions

nonisolated extension CombatBehaviorMachine {
    /// The most the time since the last hit frame raises the attack chance, reached after
    /// `lastAttackBonusSeconds`.
    static let lastAttackBonus: Float = 1.5
    static let lastAttackBonusSeconds: Float = 5

    /// The attack chance for this roll, with the staggered-target, blocking, and last-attack
    /// terms.
    func attackChance(_ inputs: CombatBehaviorInputs) -> Float {
        var chance = settings.attackChance ?? 1
        if inputs.targetIsStaggered {
            chance *= settings.staggeredAttackMult
        } else if phase == .blocking, let loop = settings.blockLoop {
            chance *= inputs.target.attack == .none ? loop.attackChanceBlockingMult
                : loop.attackChanceBlockingSwingMult
        }
        if secondsSinceShot.isFinite {
            let share = min(max(0, secondsSinceShot), Self.lastAttackBonusSeconds)
                / Self.lastAttackBonusSeconds
            chance *= 1 + (Self.lastAttackBonus - 1) * share
        }
        return chance
    }

    /// Rolls the attack chance once, for one hand.
    mutating func passesAttackRoll(_ inputs: CombatBehaviorInputs) -> Bool {
        Float(random.percent()) / 100 < attackChance(inputs)
    }
}
