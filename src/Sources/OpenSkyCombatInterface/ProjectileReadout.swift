// What `game state projectiles` shows: the shots in the air, the arrows left standing,
// and how the newest shots ended. See docs/skyrim/combat/projectiles.md.

public import OpenSkyFormatsESM

nonisolated public struct ProjectileReadout: Equatable, Sendable {
    /// One finished shot.
    nonisolated public struct Landing: Equatable, Sendable {
        public var outcome: String
        public var position: SIMD3<Float>
        public var target: ReferenceKey?
        /// The MATT of the surface struck.
        public var material: FormID?
        public var stuck = false
        public var bounced = false
        /// Health an arrow took off. A spell's damage goes through its effects instead.
        public var damage: Float = 0
        /// For a spell: the actors it was applied to, the effect entries it handed on,
        /// and the targets that refused it. Nil for an arrow or a spell that reached
        /// nobody.
        public var spellTargets: Int?
        public var spellEntries: Int?
        public var spellRefusals: Int?
        /// Each hostile entry's magnitude after resistance, in application order.
        public var spellMagnitudes: [Float] = []
        /// For a spell: entries that landed, entries skipped for their conditions or an
        /// unresolved effect, and the health the hit took off.
        public var spellLanded: Int?
        public var spellSkipped: Int?
        public var spellHealthTaken: Float?
        public var spellOutcomes: [String] = []

        public init(outcome: String, position: SIMD3<Float>) {
            self.outcome = outcome
            self.position = position
        }
    }

    /// The facts of the last player shot's kill cam release check, and its verdict.
    nonisolated public struct KillCamCheck: Equatable, Sendable {
        public var target: ReferenceKey
        public var enemiesInCombat: Int
        public var targetAlive: Bool
        public var hitKills: Bool
        public var damage: Float
        public var clearLine: Bool
        public var distance: Float
        /// The chance in percent, or nil when the check passes at once.
        public var chance: Float?
        public var roll: Float
        public var plays: Bool

        public init(
            target: ReferenceKey, enemiesInCombat: Int, targetAlive: Bool, hitKills: Bool,
            damage: Float, clearLine: Bool, distance: Float
        ) {
            self.target = target
            self.enemiesInCombat = enemiesInCombat
            self.targetAlive = targetAlive
            self.hitKills = hitKills
            self.damage = damage
            self.clearLine = clearLine
            self.distance = distance
            chance = nil
            roll = 0
            plays = false
        }
    }

    public var inFlight = 0
    /// The arrows that bounced and are loose objects now, oldest first.
    public var bounced: [ReferenceKey] = []
    /// The spawned arrows standing in the world, oldest first.
    public var stuck: [ReferenceKey] = []
    /// The projectiles that hang on an actor, oldest first.
    public var hung: [HungProjectileRow] = []
    /// The newest finished shots, oldest first.
    public var landings: [Landing] = []
    public var lastKillCamCheck: KillCamCheck?
    /// The `PGRE` trap runes a cell placed, still waiting.
    public var placedRunes: [PlacedRuneRow] = []

    public init() {}
}

/// One projectile that hangs on an actor: whom, which node, and for how long.
nonisolated public struct HungProjectileRow: Equatable, Sendable {
    public let actor: ReferenceKey
    public let node: String
    public let age: Float

    public init(actor: ReferenceKey, node: String, age: Float) {
        self.actor = actor
        self.node = node
        self.age = age
    }
}

/// One waiting `PGRE` rune: its reference, where it waits, and whether its fuse burns.
nonisolated public struct PlacedRuneRow: Equatable, Sendable {
    public let key: ReferenceKey
    public let position: SIMD3<Float>
    public let burning: Bool

    public init(key: ReferenceKey, position: SIMD3<Float>, burning: Bool) {
        self.key = key
        self.position = position
        self.burning = burning
    }
}
