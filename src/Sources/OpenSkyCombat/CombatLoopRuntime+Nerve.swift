// How strong each fighter takes its side to be, which its Confidence weighs against a flight.
// See docs/skyrim/combat/strength.md#threat-ratio.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM

/// One fighter's Confidence and threat ratio, for the length of one fight.
nonisolated struct CombatNerve: Equatable, Sendable {
    /// The ratio before the first combat event.
    static let untouchedRatio: Float = 100

    static let foolhardy: Float = 4

    /// Read at the first combat update. A later change does nothing in that fight.
    var confidence: Float?
    /// The random step on the Confidence.
    var modifier: Float = 0
    var ratio = untouchedRatio
    /// Seconds until the ratio is measured again.
    var untilRatio: Float = 0
    /// When another actor last attacked or hit it, on the step clock.
    var attackedAt: Double?

    /// One step up for the rest of the fight. False for a Cowardly actor, and at the top.
    mutating func raise() -> Bool {
        guard let confidence, confidence > 0, confidence < Self.foolhardy else { return false }
        self.confidence = min(confidence + 1, Self.foolhardy)
        return true
    }
}

extension CombatLoopRuntime {
    /// Measures each fighter's threat ratio when it is due.
    func stepNerves(world: any CombatLoopWorld) {
        for group in groups.ordered {
            for key in group.fighters {
                var nerve = nerves[key] ?? CombatNerve()
                if nerve.confidence == nil, let confidence = world.combatConfidence(of: key) {
                    nerve.confidence = confidence
                    let range = combatAI.confidenceModifierRange
                    let unit = Float(nerveRandom.next() % 1001) / 1000
                    nerve.modifier = range.lowerBound + unit * (range.upperBound - range.lowerBound)
                }
                nerve.untilRatio -= Self.fixedStepSeconds
                if nerve.untilRatio <= 0, machines[key]?.phase != .fleeing {
                    nerve.untilRatio = combatAI.threatRatioUpdateSeconds
                    nerve.ratio = threatRatio(of: key, in: group, world: world)
                }
                nerves[key] = nerve
            }
        }
    }

    /// What `key` makes of its chances. Nil without actor values.
    func temperament(of key: ReferenceKey) -> CombatTemperament? {
        guard let nerve = nerves[key], let confidence = nerve.confidence else { return nil }
        return CombatTemperament(
            confidence: confidence, modifier: nerve.modifier, strengthRatio: nerve.ratio,
            settings: combatAI
        )
    }

    /// The members' strength over the targets'. Those that flee are left out of both.
    private func threatRatio(
        of key: ReferenceKey, in group: CombatGroup, world: any CombatLoopWorld
    ) -> Float {
        let sinceEvent = musicState.fighters[key]?.sinceCombatEvent ?? .infinity
        guard
            sinceEvent <= CombatMusicState.combatEventSeconds,
            world.combatAggression(of: key) < AggroRadiusRule.frenzied
        else { return CombatNerve.untouchedRatio }
        let music = BattleMusic(owner: self)
        let sums = music.strengths(of: group, world: world)
        guard sums.targets > 0 else { return CombatNerve.untouchedRatio }
        return sums.members / sums.targets
    }

    /// Another actor's attack or hit reached `key`.
    func noteCombatEvent(on key: ReferenceKey) {
        musicState.fighters[key]?.sinceCombatEvent = 0
        musicState.struck.insert(key)
        nerves[key]?.attackedAt = stepSeconds
    }
}
