// The runes that wait on the ground, as a save keeps them
// (docs/skyrim/magic/runes.md#in-a-save). They are kept on the player, for every caster.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One waiting rune. The spell's record gives the rest of what it does.
nonisolated public struct SavedRune: Equatable, Sendable {
    /// What the cast made of one entry of the spell: a dual cast or a perk changes it.
    public struct Strength: Equatable, Sendable {
        public let magnitude: Float
        public let area: UInt32
        public let duration: UInt32

        public init(magnitude: Float, area: UInt32, duration: UInt32) {
            self.magnitude = magnitude
            self.area = area
            self.duration = duration
        }
    }

    public struct Flags: OptionSet, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let dualCast = Self(rawValue: 1)
        /// No actor cast it, so `caster` names the record.
        public static let hasNoCaster = Self(rawValue: 2)
        public static let earnsSkillOnLanding = Self(rawValue: 4)
        /// The player failed the roll against this rune.
        public static let ignoresPlayer = Self(rawValue: 8)
    }

    /// The trigger and the seconds left on the fuse.
    public struct Countdown: Equatable, Sendable {
        public let trigger: ReferenceKey
        public let remaining: Float

        public init(trigger: ReferenceKey, remaining: Float) {
            self.trigger = trigger
            self.remaining = remaining
        }
    }

    public let spell: ReferenceKey
    public let caster: ReferenceKey
    public var hand: SpellHand?
    public var flags: Flags = []
    public var strengths: [Strength] = []
    public var position = SIMD3<Float>()
    public var cell: CellSceneLocation?
    public var age: Float = 0
    public var countdown: Countdown?

    public init(spell: ReferenceKey, caster: ReferenceKey) {
        self.spell = spell
        self.caster = caster
    }
}

nonisolated public struct PlacedRunesState: WorldStateComponent, Equatable, Sendable {
    public var runes: [SavedRune]

    public init(runes: [SavedRune] = []) {
        self.runes = runes
    }

    public static var componentKind: WorldStateComponentKind {
        .placedRunes
    }
}

nonisolated extension WorldStateComponentKind {
    /// Changes on every step while a rune waits, because its age is saved.
    public static let placedRunes = Self(
        rawValue: "placedRunes", order: 73, affectsCellBuild: false
    )
}
