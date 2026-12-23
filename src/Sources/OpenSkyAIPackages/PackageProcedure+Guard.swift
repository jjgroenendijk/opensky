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
        isWarning ? intruder : nil
    }

    /// `far` is the warn distance, the area's radius the warn-or-attack distance, and `near`
    /// the attack distance. They run from the area's centre reference, or from the guard
    /// when the area has none.
    private func guardZone(_ senses: PackageSenses) -> AggroZone {
        guard let intruder = senses.watched else { return .outside }
        let zone = AggroRadiusRule.zone(
            distance: simd_distance(intruder, origin(senses)),
            radius: AggroRadius(warn: setup.far, warnOrAttack: radius, attack: setup.near)
        )
        // A whole cell has no limit, so the intruder is always inside.
        guard placeReference == nil else { return zone }
        if setup.areaCell == nil {
            guard isWarning || finds(intruder, senses: senses) else { return .outside }
            guard senses.isInsideArea else { return zone }
        }
        return zone == .attack ? .attack : .warnOrAttack
    }

    /// The first suspect the guard knows of in its search. While it warns, only one that is
    /// nearer to the centre than the `present` intruder, measured flat, takes its place.
    func chosenIntruder(
        among suspects: [GuardSuspect], present: SIMD3<Float>?, senses: PackageSenses
    ) -> ReferenceKey? {
        let found = suspects.filter { $0.isKnown && finds($0.point, senses: senses) }
        guard isWarning else { return found.first?.key }
        guard let present else { return nil }
        let origin = origin(senses)
        func distance(_ point: SIMD3<Float>) -> Float {
            simd_distance(SIMD2(point.x, point.y), SIMD2(origin.x, origin.y))
        }
        let nearest = found.min { distance($0.point) < distance($1.point) }
        return nearest.flatMap { distance($0.point) < distance(present) ? $0.key : nil }
    }

    /// Where the distances run from.
    private func origin(_ senses: PackageSenses) -> SIMD3<Float> {
        placeReference == nil ? senses.actor : center
    }

    /// The first search for an intruder is round the area's own point, as far flat as up
    /// and down, by a guard in the point's cell or worldspace.
    private func finds(_ intruder: SIMD3<Float>, senses: PackageSenses) -> Bool {
        guard setup.areaCell == nil else { return true }
        guard senses.isInPlaceSpace else { return false }
        let offset = intruder - center
        let limit = max(setup.far, radius, setup.near, Self.minimumPointRadius)
        return simd_length(SIMD2(offset.x, offset.y)) <= limit && abs(offset.z) <= limit
    }

    mutating func guardArea(_ senses: PackageSenses) -> [PackageProcedureCommand] {
        guardSuspects = senses.suspects
        guard state == .waiting else { return [] }
        if let chosen = senses.intruder, chosen != intruder {
            intruder = chosen
            guardWatch.undetected = 0
            if isWarning {
                return act(.watchIntruder(chosen))
            }
        }
        guard let intruder else { return [] }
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
