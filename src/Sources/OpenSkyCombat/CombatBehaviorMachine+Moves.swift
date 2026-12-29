// The machine's side of the movement loop: a fighter with a combat style moves by it beside
// its attacks, guards, and casts. See docs/skyrim/combat/movement.md.

import Foundation
import OpenSkyCombatInterface
import simd

nonisolated extension CombatBehaviorMachine {
    /// `step` with what the movement loop does now. The loop runs in every phase of the fight
    /// but a stagger, whose clip moves the fighter, and the air stages of a flying one.
    mutating func moving(
        _ step: CombatBehaviorStep, inputs: CombatBehaviorInputs, seconds: Float
    ) -> CombatBehaviorStep {
        guard phase.isEngaged, phase != .fleeing, phase != .searching, inputs.isTargetAlive else {
            moves.reset()
            return step
        }
        if inputs.flies, flight.stage != .ground, phase.isWaitingToAttack {
            moves.reset()
            return step
        }
        var step = step
        step.command = nil
        step.pace = nil
        guard phase != .staggered else { return step }
        let isFirst = moves.clock == 0
        var move = moves.advance(
            by: seconds, inputs: inputs, rules: moveRules(inputs), random: &random
        )
        if isFirst, !move.startsWalk {
            // The walk of its package, its search, or its flight ends here.
            move.stops = true
        }
        step.move = move
        return step
    }

    private func moveRules(_ inputs: CombatBehaviorInputs) -> CombatMoveLoop.Rules {
        CombatMoveLoop.Rules(
            settings: settings, radii: advanceRadii(inputs), approachPace: approachPace(inputs),
            isAttacking: phase.isMeleeAttack
        )
    }

    /// The world took or refused the walk of the last order.
    public mutating func noteMove(accepted: Bool, retries: Bool) {
        moves.note(accepted: accepted, retries: retries)
    }

    /// The close-range move under way, for the readout.
    var closeMoveKind: String? {
        moves.move?.kind.rawValue
    }

    /// Moves started since construction.
    var closeMoveCount: Int {
        moves.startedCount
    }

    var moveBranch: String? {
        moves.branch?.rawValue
    }

    /// Whether the fighter keeps its face on its target.
    func facesTarget(_ inputs: CombatBehaviorInputs) -> Bool {
        moves.facesTarget(inputs)
    }
}

nonisolated extension CombatMoveStep {
    var startsWalk: Bool {
        order.map { $0.way != .stand } ?? false
    }
}
