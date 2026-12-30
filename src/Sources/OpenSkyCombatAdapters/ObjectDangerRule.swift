// When a damaged object is a threat because it may explode soon. Pure.
// See docs/skyrim/ai/danger-avoidance.md#what-counts-as-a-threat.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

nonisolated enum ObjectDangerRule {
    static let leastRadius: Float = 100
    static let leastDamage: Float = 25
    /// How soon the object's own damage has to bring the explosion.
    static let burnSeconds: Float = 5
    /// The damage left below which one more hit may bring it, and how long that counts.
    static let nearDamage: Float = 30
    static let nearSeconds: Float = 3

    static func danger(
        in outlook: DestructionOutlook, explosion: (ReferenceKey) -> ExplosionSpec?
    ) -> ObjectDanger? {
        for blast in outlook.blasts {
            guard
                let spec = explosion(blast.explosion),
                spec.radius >= leastRadius, spec.damage >= leastDamage
            else { continue }
            let burn = outlook.selfDamagePerSecond > 0
                ? blast.damageLeft / outlook.selfDamagePerSecond : .infinity
            let seconds: Float? = burn <= burnSeconds
                ? burn : blast.damageLeft < nearDamage ? nearSeconds : nil
            return seconds.map {
                ObjectDanger(secondsLeft: $0, damage: spec.damage, radius: spec.radius)
            }
        }
        return nil
    }
}

extension DestructionBurns {
    mutating func advanceDangers(_ seconds: Float) {
        guard !dangers.isEmpty, seconds.isFinite, seconds > 0 else { return }
        dangers = dangers.compactMapValues { danger in
            var danger = danger
            danger.secondsLeft -= seconds
            return danger.secondsLeft > 0 ? danger : nil
        }
    }
}
