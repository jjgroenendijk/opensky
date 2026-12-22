// The Guard procedure: it warns an intruder and attacks by the aggro radius rule, with its
// own three distances. docs/skyrim/ai/package-schedules.md#guard.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// Seconds the guard keeps its head on an intruder it no longer warns.
    public static let guardLookSeconds: Float = 5

    /// The smallest area radius of a guard at a point.
    static let minimumPointRadius: Float = 100

    /// True while the guard warns an intruder, also before its first line.
    var isWarning: Bool {
        kind == .guardArea && guardWatch.zone != .outside
    }

    /// Whom the guard warns now.
    var warnedIntruder: ReferenceKey? {
        isWarning ? setup.watched : nil
    }

    /// `far` is the warn distance, the area's radius the warn-or-attack distance, and `near`
    /// the attack distance. They run from the area's centre reference, or from the guard
    /// when the area has none.
    private func guardZone(_ senses: PackageSenses) -> AggroZone {
        guard let intruder = senses.watched else { return .outside }
        let origin = placeReference == nil ? senses.actor : center
        let zone = AggroRadiusRule.zone(
            distance: simd_distance(intruder, origin),
            radius: AggroRadius(warn: setup.far, warnOrAttack: radius, attack: setup.near)
        )
        // A whole cell has no limit, so the intruder is always inside.
        guard placeReference == nil else { return zone }
        if setup.areaCell == nil {
            guard isWarning || findsAtPoint(intruder, senses: senses) else { return .outside }
            guard senses.isInsideArea else { return zone }
        }
        return zone == .attack ? .attack : .warnOrAttack
    }

    /// The first search for an intruder is round the area's own point, as far flat as up
    /// and down, by a guard in the point's cell or worldspace.
    private func findsAtPoint(_ intruder: SIMD3<Float>, senses: PackageSenses) -> Bool {
        guard senses.isInPlaceSpace else { return false }
        let offset = intruder - center
        let limit = max(setup.far, radius, setup.near, Self.minimumPointRadius)
        return simd_length(SIMD2(offset.x, offset.y)) <= limit && abs(offset.z) <= limit
    }

    mutating func guardArea(_ senses: PackageSenses) -> [PackageProcedureCommand] {
        guard state == .waiting, let intruder = setup.watched else { return [] }
        let wasWarning = isWarning
        let elapsed = wasWarning ? guardSeconds : 0
        guardSeconds = 0
        let step = AggroRadiusRule.advance(
            guardWatch, zone: guardZone(senses), by: elapsed,
            interval: setup.guardWarnings.warningSeconds, awareness: senses.awareness,
            faces: senses.facesWatched
        )
        guardWatch = step.watch
        switch step.outcome {
        case .attacks:
            guardWatch = AggroWatch()
            let ends = wasWarning ? act(.endWarning(intruder, sheathes: false)) : []
            return ends + act(.attack(intruder, startsCombat: true))
        case .warns:
            return act(.warn(intruder))
        case .waits where isWarning != wasWarning:
            return act(isWarning ? .threaten(intruder) : .endWarning(intruder, sheathes: true))
        case .waits:
            return []
        }
    }
}
