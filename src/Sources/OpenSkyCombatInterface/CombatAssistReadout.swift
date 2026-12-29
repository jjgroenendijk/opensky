// What `state assist` shows of the combat helper rules: attack tracking, projectile
// auto-aim, danger avoidance, and hit reactions. docs/skyrim/combat/assist.md.

public import OpenSkyFormatsESM
import simd

nonisolated public struct CombatAssistReadout: Equatable, Sendable {
    /// One attacker that faces its aim through a melee attack.
    public struct Track: Equatable, Sendable {
        public var attacker: ReferenceKey
        public var target: ReferenceKey
        public var aim: SIMD3<Float>
        public var refreshes: Int

        public init(
            attacker: ReferenceKey,
            target: ReferenceKey,
            aim: SIMD3<Float>,
            refreshes: Int
        ) {
            self.attacker = attacker
            self.target = target
            self.aim = aim
            self.refreshes = refreshes
        }
    }

    /// The attack an NPC's pick chose for its swing in progress.
    public struct AttackPick: Equatable, Sendable {
        public var attacker: ReferenceKey
        /// The `ATKE` event, such as `attackPowerStart_Forward`.
        public var event: String
        public var isPowerAttack: Bool
        public var knockdown: Float

        public init(attacker: ReferenceKey, event: String, isPowerAttack: Bool, knockdown: Float) {
            self.attacker = attacker
            self.event = event
            self.isPowerAttack = isPowerAttack
            self.knockdown = knockdown
        }
    }

    /// One fighter's back off, circle, or fall back moves.
    nonisolated public struct CloseMoves: Equatable, Sendable {
        public var actor: ReferenceKey
        /// `backOff`, `circle`, `fallBack`, `reposition`, `surround`, `distantCircle`, or
        /// `strafe`; nil between moves.
        public var current: String?
        public var started: Int
        /// The bearing from the target of the place the fighter holds, in degrees.
        public var placeDegrees: Float?
        /// Which part of the movement loop runs: `close`, `flanking`, or `ranged`.
        public var branch: String?

        public init(
            actor: ReferenceKey, current: String?, started: Int, placeDegrees: Float? = nil,
            branch: String? = nil
        ) {
            self.actor = actor
            self.current = current
            self.started = started
            self.placeDegrees = placeDegrees
            self.branch = branch
        }
    }

    /// One styled fighter's block loop.
    nonisolated public struct Guards: Equatable, Sendable {
        public var actor: ReferenceKey
        /// `block` or `blockAttack` while the guard is up; nil otherwise.
        public var current: String?
        public var raised: Int
        public var bashes: Int

        public init(actor: ReferenceKey, current: String?, raised: Int, bashes: Int) {
            self.actor = actor
            self.current = current
            self.raised = raised
            self.bashes = bashes
        }
    }

    /// One spell, scroll, staff, shout, or potion an NPC fighter has chosen.
    nonisolated public struct Magic: Equatable, Sendable {
        public var actor: ReferenceKey
        /// `right`, `left`, `voice`, or `potion`.
        public var place: String
        public var spell: ReferenceKey
        /// What the choice uses it for, such as `attack` or `ward`.
        public var use: String
        public var isCasting: Bool

        public init(
            actor: ReferenceKey, place: String, spell: ReferenceKey, use: String, isCasting: Bool
        ) {
            self.actor = actor
            self.place = place
            self.spell = spell
            self.use = use
            self.isCasting = isCasting
        }
    }

    public var tracks: [Track] = []
    public var attackPicks: [AttackPick] = []
    public var closeMoves: [CloseMoves] = []
    public var guards: [Guards] = []
    public var magic: [Magic] = []
    /// The target the player's last shot turned toward. Nil when it turned to none.
    public var autoAim: ProjectileAimCandidate?
    public var threats: [DangerThreat] = []
    public var watches: [ReferenceKey: CombatDangerWatch] = [:]
    /// The last hits and their reactions, oldest first.
    public var reactions: [HitReactionReport] = []

    public init() {}
}
