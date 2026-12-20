// Damaging water: an actor wet to 1 % of its height or more loses the water type's damage
// each second. See docs/skyrim/world/walk-mode.md.

/// The health damaging water takes from one actor in one frame.
nonisolated public enum DamagingWater {
    /// The share of its height an actor must stand in the water.
    public static let wetShare: Float = 0.01

    /// The loss before the difficulty scale, or 0 when the actor is dry enough, walks on
    /// water, or the water does no damage.
    public static func loss(
        wetness: (depth: Float, height: Float), damagePerSecond: Float, seconds: Float,
        walksOnWater: Bool
    ) -> Float {
        guard
            !walksOnWater, wetness.height > 0, wetness.depth >= wetness.height * wetShare,
            damagePerSecond.isFinite, damagePerSecond > 0, seconds.isFinite, seconds > 0
        else { return 0 }
        return damagePerSecond * seconds
    }

    /// True when the water takes no health from the actor, which still reacts in pain.
    /// The player is spared by god mode or ghost; an NPC by its base's invulnerable
    /// flag or ghost. Nobody is spared during a kill move; essential actors never are.
    public static func spares(_ actor: Actor) -> Bool {
        guard !actor.inKillMove else { return false }
        return actor.ghost || (actor.isPlayer ? actor.godMode : actor.invulnerable)
    }

    /// What the spared rule reads of one actor.
    public struct Actor: Sendable {
        public var isPlayer: Bool
        public var godMode = false
        public var invulnerable = false
        public var ghost = false
        public var inKillMove = false

        public init(
            isPlayer: Bool, godMode: Bool = false, invulnerable: Bool = false, ghost: Bool = false,
            inKillMove: Bool = false
        ) {
            self.isPlayer = isPlayer
            self.godMode = godMode
            self.invulnerable = invulnerable
            self.ghost = ghost
            self.inKillMove = inKillMove
        }
    }
}
