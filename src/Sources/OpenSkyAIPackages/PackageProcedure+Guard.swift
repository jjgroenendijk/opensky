// The Guard procedure: it warns an intruder and attacks by the aggro radius rule, with its
// own three distances. docs/skyrim/ai/aggro-radius.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// Seconds the guard keeps its head on an intruder it no longer warns.
    public static let guardLookSeconds: Float = 5

    /// True while the guard warns an intruder, also before its first line.
    var isWarning: Bool {
        kind == .guardArea && guardWatch.zone != .outside
    }

    /// Whom the guard warns now.
    var warnedIntruder: ReferenceKey? {
        isWarning ? setup.watched : nil
    }

    /// `far` is the warn distance, the area's radius the warn-or-attack distance, and `near`
    /// the attack distance, all from the area's centre. An area without a centre reference
    /// has no distances: the intruder is inside it or not.
    private func guardZone(_ senses: PackageSenses) -> AggroZone {
        guard let intruder = senses.watched else { return .outside }
        if setup.areaCell != nil {
            return senses.isInsideArea ? .warnOrAttack : .outside
        }
        return AggroRadiusRule.zone(
            distance: simd_distance(intruder, center),
            radius: AggroRadius(warn: setup.far, warnOrAttack: radius, attack: setup.near)
        )
    }

    mutating func guardArea(_ senses: PackageSenses) -> [PackageProcedureCommand] {
        guard state == .waiting, let intruder = setup.watched else { return [] }
        let wasWarning = isWarning
        let elapsed = wasWarning ? guardSeconds : 0
        guardSeconds = 0
        let step = AggroRadiusRule.advance(
            guardWatch, zone: guardZone(senses), by: elapsed,
            interval: setup.guardWarnings.warningSeconds
        )
        guardWatch = step.watch
        switch step.outcome {
        case .attacks:
            guardWatch = AggroWatch()
            let ends = wasWarning ? act(.endWarning(intruder, sheathes: false)) : []
            return ends + act(.attack(intruder, startsCombat: true))
        case .warns:
            return act(.warn(intruder, speaks: senses.facesWatched))
        case .waits where isWarning != wasWarning:
            return act(isWarning ? .threaten(intruder) : .endWarning(intruder, sheathes: true))
        case .waits:
            return []
        }
    }
}
