// The members of a combat group below the High process level. They make no real check, but they
// still tell their group of a near target.
// See docs/skyrim/ai/detection.md#members-below-the-high-process-level.

import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

nonisolated struct DistantGroupWatch: Equatable {
    /// The first report of a group comes this long after it started, then one each second.
    static let firstSeconds: Float = 0.5
    static let reportSeconds: Float = 1
    /// What a member below High adds for a target below High.
    static let detectedValue: Float = 1
    static let sightingValue: Float = 100

    var pairs: [PerceptionDistantPair] = []
    /// The step of the next report of each group.
    private var reportSteps: [Int: Int] = [:]

    /// The groups whose members report in `step`.
    mutating func dueGroups(
        _ groups: Set<Int>, step: Int, steps: (Float) -> Int
    ) -> Set<Int> {
        var due: Set<Int> = []
        var next: [Int: Int] = [:]
        for group in groups {
            guard let report = reportSteps[group] else {
                next[group] = step + steps(Self.firstSeconds)
                continue
            }
            guard report <= step else {
                next[group] = report
                continue
            }
            due.insert(group)
            next[group] = report + steps(Self.reportSeconds)
        }
        reportSteps = next
        return due
    }
}

extension PerceptionRuntime {
    private var nearDistantPairs: [PerceptionDistantPair] {
        distantWatch.pairs.filter { $0.distance < settings.lowDetectionDistance.value }
    }

    /// The place of each target below High that a member below High is near.
    func distantDetections() -> [CombatRecordKey: SIMD3<Float>] {
        guard !distantWatch.pairs.isEmpty else { return [:] }
        let found = nearDistantPairs.filter { !$0.isTargetHigh }
        return Dictionary(found.map { (groups.record(of: $0.pair), $0.targetFeet) }) { one, _ in
            one
        }
    }

    /// A target that no member at High can check.
    func advanceDistant(_ record: CombatRecordKey, place: SIMD3<Float>) {
        let value = DistantGroupWatch.detectedValue
        bestValues[record] = value
        let isOver = value > stealthPoints.threshold(isSneaking: false)
        let sighting = CombatTargetSighting(
            value: value, counts: isOver || pool(of: record).points <= 0, position: place
        )
        settle(record, sighting: sighting, highest: value, isOver: isOver)
    }

    /// Once a second each member below High reports its near targets as seen.
    func reportDistantSightings() {
        let due = distantWatch.dueGroups(groups.ids, step: stepCount, steps: Self.steps(in:))
        guard !due.isEmpty, !distantWatch.pairs.isEmpty else { return }
        for report in nearDistantPairs {
            let record = groups.record(of: report.pair)
            guard let group = record.group, due.contains(group) else { continue }
            bestValues[record] = max(bestValues[record] ?? 0, DistantGroupWatch.sightingValue)
            tracks[record, default: newTrack(of: record)].see(at: report.targetFeet)
            var points = pool(of: record)
            points.cap(at: 0)
            pools[record] = points
        }
    }
}
