// The two sets of an NPC fighter's equipment choice, and which one gives the range it moves
// by (docs/skyrim/combat/equipment-movement.md).

/// The score and range of the attacks in one set.
nonisolated struct CombatEquipmentSetMeasure: Equatable, Sendable {
    var score: Float = 0
    /// The smallest of the counted attacks; without one, any distance.
    var maximum = Float.infinity
    var best = Float.infinity

    init() {}

    /// Counts the attacks of `taken` that reach `distanceLimit`, with their scores from `list`,
    /// where no bonus and no distance changed them.
    init(
        of taken: [CombatEquipmentEntry], in list: [CombatEquipmentEntry], distanceLimit: Float
    ) {
        for entry in taken where entry.itemClass == .attack {
            guard
                let plain = list.first(where: {
                    $0.item == entry.item && $0.slots == entry.slots
                }),
                plain.score > CombatEquipmentChoice.furtherAttackShare * score,
                plain.range.map({ $0.maximum >= distanceLimit }) ?? true
            else { continue }
            score += plain.score
            if let range = plain.range {
                maximum = min(maximum, range.maximum)
                best = min(best, range.best)
            }
        }
    }
}

nonisolated struct CombatEquipmentSets: Equatable, Sendable {
    var ideal: CombatEquipmentSetMeasure
    var useNow: CombatEquipmentSetMeasure
    var radii: Float
    var targetRange: Float

    /// The set that gives the range to move by: the ideal one when it is shorter, and the
    /// target is near or its score is that much better.
    func moving(
        distance: Float, distanceSoon: Float, style: CombatStyleTuning
    ) -> CombatEquipmentSetMeasure {
        let situation = CombatEquipmentSituation(
            distance: distance, distanceSoon: distanceSoon, radii: radii, targetRange: targetRange
        )
        let isBetter = ideal.score > Self.scoreFactor(style) * useNow.score
        return ideal.maximum < useNow.maximum && (situation.isNear || isBetter) ? ideal : useNow
    }

    /// 1.5 for an offensive style, 2 for a middle one, and 10 for a defensive one.
    static func scoreFactor(_ style: CombatStyleTuning) -> Float {
        let lean = style.defensiveMultiplier - style.offensiveMultiplier
        let x = lean.isFinite ? min(max(lean, -1), 1) : 0
        return x <= 0 ? 2 + 0.5 * x : 2 + 8 * x
    }
}
