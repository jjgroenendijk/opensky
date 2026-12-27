// Record-authored non-primary actor values. An auto-calc actor's skills are
// `iAVDSkillStart` + race bonus + 8 points per level spread by class weight, up to 100.
// Any other actor's are DNAM's base skill plus its skill mod. RACE DATA and NPC_ ACBS give
// carry weight, mass, unarmed damage and `Speed Mult`.
// See docs/skyrim/progression/actor-values.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated extension ActorValueDerivation {
    /// Base values for every non-primary value the records author, by table index.
    /// Sparse: a missing index reads `ActorValueIdentity.defaultValue(at:)`. The
    /// eighteen skills are always present.
    public static func generalBaseValues(
        inputs: ActorValueInputs,
        settings: ActorValueLevelSettings = .documentedDefaults,
        playerLevel: Int = 1
    ) -> [Int32: Float] {
        var values = skillBaseValues(
            inputs: inputs,
            settings: settings,
            playerLevel: playerLevel
        )
        values[ActorValueIndex.speedMult] = Float(inputs.stats.speedMultiplier)
        values[ActorValueIndex.carryWeight] = finite(inputs.race.baseCarryWeight)
        values[ActorValueIndex.unarmedDamage] = finite(inputs.race.unarmedDamage)
        values[ActorValueIndex.mass] = finite(inputs.race.baseMass)
        values[ActorValueIndex.bowSpeedBonus] = finite(settings.defaultBowSpeedBonus)
        return values
    }

    /// The eighteen skills. Without auto-calc they are the record's own DNAM numbers.
    /// With it, and for a subject with no DNAM such as the player, they are
    /// `iAVDSkillStart`, the race's bonuses, and an auto-calc actor's class spread.
    public static func skillBaseValues(
        inputs: ActorValueInputs,
        settings: ActorValueLevelSettings = .documentedDefaults,
        playerLevel: Int = 1
    ) -> [Int32: Float] {
        var values: [Int32: Float] = [:]
        if !inputs.autoCalculatesStats, let authored = inputs.stats.skills {
            for index in ActorValueIdentity.skillIndices {
                values[index] = authored.value(at: index)
            }
            return values
        }
        for index in ActorValueIdentity.skillIndices {
            values[index] = Float(max(0, settings.skillStart))
        }
        for bonus in inputs.race.skillBonuses where ActorValueIdentity.isVanilla(
            index: bonus.actorValue
        ) {
            values[bonus.actorValue, default: 0] += finite(bonus.bonus)
        }
        guard inputs.autoCalculatesStats else { return values }
        let maximum = Float(settings.skillMaximum)
        var room: [Int32: Int] = [:]
        for index in ActorValueIdentity.skillIndices {
            let value = min(values[index] ?? 0, maximum)
            values[index] = value
            room[index] = Int(maximum - value)
        }
        let levelsGained = max(0, level(inputs: inputs, playerLevel: playerLevel) - 1)
        let spread = distributeSkillPoints(
            points: settings.skillPointsPerLevel * levelsGained,
            weights: inputs.skillWeights,
            room: room
        )
        for (index, points) in spread {
            values[index, default: 0] += Float(points)
        }
        return values
    }

    /// Spreads `points` across the eighteen skills by class weight. Points above a
    /// skill's `room` go back and are spread again over the skills that still have room.
    /// Returns whole points per index, omitting zeros. Zero weights spread nothing.
    public static func distributeSkillPoints(
        points: Int,
        weights: CharacterClass.SkillWeights,
        room: [Int32: Int]
    ) -> [Int32: Int] {
        var room = room
        var awarded: [Int32: Int] = [:]
        var remaining = points
        while remaining > 0 {
            let open = weights.byActorValue
                .filter { $0.weight > 0 && room[$0.index, default: 0] > 0 }
            guard !open.isEmpty else { break }
            var returned = 0
            for (index, share) in shares(of: remaining, among: open) {
                let taken = min(share, room[index, default: 0])
                awarded[index, default: 0] += taken
                room[index, default: 0] -= taken
                returned += share - taken
            }
            remaining = returned
        }
        return awarded.filter { $0.value > 0 }
    }

    /// Whole sets of weights first, then the leftover one point at a time by weight. Among
    /// equal weights the higher actor value index goes first.
    private static func shares(
        of points: Int, among weighted: [(index: Int32, weight: Int)]
    ) -> [Int32: Int] {
        let total = weighted.reduce(0) { $0 + $1.weight }
        let sets = points / total
        var awarded: [Int32: Int] = [:]
        for entry in weighted {
            awarded[entry.index] = sets * entry.weight
        }
        var leftover = points - sets * total
        let order = weighted.sorted { lhs, rhs in
            lhs.weight != rhs.weight ? lhs.weight > rhs.weight : lhs.index > rhs.index
        }
        var pass = 0
        // The leftover is below the sum of the weights, so the passes always use it up.
        while leftover > 0 {
            for entry in order where leftover > 0 && entry.weight > pass {
                awarded[entry.index, default: 0] += 1
                leftover -= 1
            }
            pass += 1
        }
        return awarded
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}

/// The handful of vanilla actor-value indices this engine names in code.
///
/// Spelled once here rather than as literals at four call sites, and numbered
/// from `ActorValueIdentity.vanillaNames` — index 30 is `Speed Mult` because
/// that table says so, not because anything recalled it.
nonisolated public enum ActorValueIndex: Sendable {
    public static let speedMult: Int32 = 30
    public static let carryWeight: Int32 = 32
    public static let meleeDamage: Int32 = 34
    public static let unarmedDamage: Int32 = 35
    public static let mass: Int32 = 36
    static let damageResist: Int32 = 39
    public static let poisonResist: Int32 = 40
    public static let resistFire: Int32 = 41
    public static let resistShock: Int32 = 42
    public static let resistFrost: Int32 = 43
    public static let resistMagic: Int32 = 44
    public static let resistDisease: Int32 = 45
    public static let invisibility: Int32 = 54
    public static let bowSpeedBonus: Int32 = 78
    public static let attackDamageMult: Int32 = 154
    public static let reflectDamage: Int32 = 163
}
