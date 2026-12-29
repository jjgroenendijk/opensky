// One actor's combat strength and the totals that decide battle music
// (docs/skyrim/combat/strength.md). Pure values in and out.

import Foundation

/// What the world tells about one actor for its combat strength.
nonisolated public struct CombatStrengthFacts: Equatable, Sendable {
    /// The damage figure of each attack item the actor has equipped.
    public var attackFigures: [Float]
    /// The actor's unarmed damage, used when the figures add up to 0.
    public var unarmedDamage: Float
    /// The figure of the first entry of its attack list. Nil outside a fight, for an empty
    /// list, and for the player.
    public var inventoryBest: Float?
    /// The `DamageResist` the actor's armour and effects give.
    public var armourRating: Float
    /// Worn `ARMO` pieces that are not clothing; 0 for an actor that is not a character.
    public var armourPieces: Int
    /// Current `Health`.
    public var health: Float

    public init(
        attackFigures: [Float] = [], unarmedDamage: Float = 0, inventoryBest: Float? = nil,
        armourRating: Float = 0, armourPieces: Int = 0, health: Float = 0
    ) {
        self.attackFigures = attackFigures
        self.unarmedDamage = unarmedDamage
        self.inventoryBest = inventoryBest
        self.armourRating = armourRating
        self.armourPieces = armourPieces
        self.health = health
    }
}

nonisolated public enum CombatStrength {
    /// The speed multiplier of a bow or a crossbow; a melee weapon uses 1.
    public static let rangedSpeedMultiplier: Float = 0.2
    /// The cap of the resisted share, not the 80 % cap of one hit.
    public static let resistCap: Float = 0.99

    /// A weapon's figure: its damage with the skill scaling, times its speed, times the
    /// speed multiplier.
    public static func weaponFigure(
        damage: Float, skillMultiplier: Float = 1, speed: Float, ranged: Bool
    ) -> Float {
        let figure = finite(damage) * finite(skillMultiplier) * finite(speed)
            * (ranged ? rangedSpeedMultiplier : 1)
        return max(figure, 0)
    }

    /// A spell's figure: the sum of its effect magnitudes, divided by (cast time + 1)
    /// when its casting type divides.
    public static func spellFigure(
        magnitudeSum: Float,
        castSeconds: Float,
        divides: Bool
    ) -> Float {
        let sum = max(finite(magnitudeSum), 0)
        return divides ? sum / (max(finite(castSeconds), 0) + 1) : sum
    }

    /// Damage per second of the actor's attacks.
    public static func offense(_ facts: CombatStrengthFacts) -> Float {
        var sum = facts.attackFigures.reduce(Float(0)) { $0 + max(finite($1), 0) }
        if sum == 0 {
            sum = max(finite(facts.unarmedDamage), 0)
        }
        if let best = facts.inventoryBest {
            sum = max(sum, finite(best))
        }
        return sum
    }

    /// offense / (1 - min(0.99, rating x scaling / 100 + pieces x base)) x health.
    public static func strength(
        _ facts: CombatStrengthFacts, armourScaling: Float, armourBase: Float
    ) -> Float {
        let resisted = finite(facts.armourRating) * finite(armourScaling) / 100
            + Float(max(facts.armourPieces, 0)) * finite(armourBase)
        let share = 1 - min(resistCap, max(resisted, 0))
        return offense(facts) / share * finite(facts.health)
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? value : 0
    }
}
