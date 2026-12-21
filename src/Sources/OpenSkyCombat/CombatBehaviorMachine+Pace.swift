// The machine's side of the approach: its radii in this fight, its pace, and the timers that
// work the pace out again on the way. See docs/skyrim/combat/approach.md.

import Foundation
import OpenSkyCombatInterface
import simd

/// The move whose speed follows the distance to the target, and when the speed is due again.
nonisolated struct CombatPacedMove: Equatable, Sendable {
    let point: SIMD3<Float>
    var pace: CombatPace
    var seconds: Float = 0
}

nonisolated extension CombatBehaviorMachine {
    /// The advance radii in this fight, without the fighter's reach.
    func advanceRadii(_ inputs: CombatBehaviorInputs) -> CombatAdvanceRadii {
        guard let advance = settings.advance else {
            return CombatAdvanceRadii(inner: settings.backOffRadius, outer: settings.walkRadius)
        }
        var situation = CombatAdvanceSituation()
        situation.targetIsStaggered = inputs.targetIsStaggered
        situation.groupSize = inputs.groupSize
        situation.secondsSinceDamaged = secondsSinceDamaged
        if inputs.target.reach > 0 {
            situation.reachDifference = abs(inputs.reach - inputs.target.reach)
        }
        return advance.radii(situation)
    }

    /// How fast the fighter closes in at its distance and reach.
    func approachPace(_ inputs: CombatBehaviorInputs) -> CombatPace {
        let offset = inputs.targetPosition - inputs.actorPosition
        var facts = CombatApproachFacts(
            distance: inputs.distance, reach: inputs.reach,
            radii: advanceRadii(inputs).adding(reach: inputs.reach),
            toTarget: SIMD2(offset.x, offset.y)
        )
        facts.targetIsStaggered = inputs.targetIsStaggered
        facts.actorVelocity = SIMD2(inputs.actorVelocity.x, inputs.actorVelocity.y)
        facts.targetVelocity = SIMD2(inputs.targetVelocity.x, inputs.targetVelocity.y)
        facts.speeds = inputs.walkRunSpeeds
        return CombatApproachRule.pace(
            facts, slowdownDistance: settings.slowdownDistance,
            settings: settings.advance ?? CombatAdvanceSettings()
        )
    }

    /// Counts the time since the fighter last lost health.
    mutating func noteHealth(_ fraction: Float, seconds: Float) {
        secondsSinceDamaged += seconds
        if let lastHealthFraction, fraction < lastHealthFraction {
            secondsSinceDamaged = 0
        }
        lastHealthFraction = fraction
    }

    /// `step` with a new pace for the approach under way, when its timer is due and the pace
    /// changed. A step with a command starts the timer again.
    mutating func pacing(
        _ step: CombatBehaviorStep, inputs: CombatBehaviorInputs, seconds: Float
    ) -> CombatBehaviorStep {
        if let command = step.command {
            pacedMove = nil
            if step.pacesByDistance, let point = command.destination, let pace = step.pace {
                pacedMove = CombatPacedMove(point: point, pace: pace)
            }
            return step
        }
        guard var move = pacedMove else { return step }
        let advance = settings.advance ?? CombatAdvanceSettings()
        let interval = move.pace.brakesHard ? advance.slowdownUpdateSeconds
            : advance.updateSeconds
        move.seconds += seconds
        defer { pacedMove = move }
        guard move.seconds >= interval else { return step }
        move.seconds = 0
        let pace = approachPace(inputs)
        guard pace != move.pace else { return step }
        move.pace = pace
        var step = step
        step.repaces = move.point
        step.pace = pace
        return step
    }
}
