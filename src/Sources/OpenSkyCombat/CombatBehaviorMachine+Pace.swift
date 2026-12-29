// The machine's side of the approach: its radii in this fight and its pace. See
// docs/skyrim/combat/approach.md.

import Foundation
import OpenSkyCombatInterface
import simd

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
            distance: inputs.distance, reach: inputs.distances.greatest,
            radii: advanceRadii(inputs).adding(reach: inputs.distances.reach),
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
}
