// What a fighter with a combat style does while no attack or stagger runs. Its movement
// loop runs beside this, so nothing here moves it.
// See docs/skyrim/combat/blocking.md#loops-that-run-together.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions

nonisolated extension CombatBehaviorMachine {
    /// `fCombatAttackAnimationDrivenDelayTime`: after an attack that drove the body, the next
    /// one waits this long at most for the movement to settle.
    static let drivenDelaySeconds: Float = 1.5

    /// One step of the action loops: the block loop, then the attack roll.
    mutating func advanceReady(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        settleReady(inputs)
        if phase == .blocking, let loop = settings.blockLoop {
            return advanceGuard(inputs, loop: loop)
        }
        if let defence = blockLoopPass(inputs) {
            return defence
        }
        return rolledAttack(inputs) ?? unchanged()
    }

    /// The attack a due roll starts. Nil when none does.
    mutating func rolledAttack(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep? {
        guard inputs.weaponOut, !waitsForClip(inputs) else { return nil }
        for hand in inputs.attackHands where handRolls.isDue(hand) {
            handRolls.wait(settings.attackRollSeconds, for: hand)
            if let range = inputs.archery {
                return shot(inputs, range: range)
            }
            guard passesAttackRoll(inputs) else { continue }
            attackHand = inputs.holdsLeftWeapon ? hand : nil
            let step = startGatedAttack(inputs)
            if step.startedAttack {
                return step
            }
        }
        return nil
    }

    /// The world found no attack that starts: the fighter is ready again. The hand that tried
    /// waits as after any pass that started nothing, and the other hand keeps its own wait.
    public mutating func cancelAttack() {
        guard phase == .windup, !blockLoop.isBashing else { return }
        attackCount -= 1
        blockLoop.raised = blockLoop.dropped
        let rolls = handRolls
        enter(blockLoop.raised == nil ? .spacing : .blocking)
        handRolls = rolls
    }

    private func waitsForClip(_ inputs: CombatBehaviorInputs) -> Bool {
        inputs.moves.clipDrives && secondsSinceAttackEnd < Self.drivenDelaySeconds
    }

    /// `approaching` and `spacing` only say whether the target is in reach.
    private mutating func settleReady(_ inputs: CombatBehaviorInputs) {
        guard phase != .blocking else { return }
        let isNear = inputs.distance <= inputs.holdDistance(settings: settings)
        let next: CombatBehaviorPhase = isNear ? .spacing : .approaching
        if next != phase {
            enter(next)
        }
    }
}
