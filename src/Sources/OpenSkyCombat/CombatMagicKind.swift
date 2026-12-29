// What a spell, scroll, staff, shout, or potion does for an NPC fighter, and what follows
// from it (docs/skyrim/combat/magic-choice.md, docs/skyrim/combat/equipment.md).

/// The use an NPC makes of a magic item. Its deciding effect gives it.
nonisolated public enum CombatMagicKind: String, CaseIterable, Hashable, Sendable {
    case attack
    case stagger
    case disarm
    case command
    case banish
    case turnUndead
    case paralysis
    case script
    case restoreHealth
    case restoreMagicka
    case ward
    case armour
    case summon
    case cloak
    case light
    case invisibility
    case boundWeapon
    case reanimate

    /// An effect that lasts this long counts as a long one.
    static let longSeconds: Float = 30
    static let longParalysisSeconds: Float = 10
    /// Between two spells of one of the kinds that pause.
    static let pauseSeconds: Float = 30

    /// The seconds a concentration spell of this kind is meant to run, which its cost counts:
    /// `fCombatMagic...MinCastTime`.
    public var minimumCastSeconds: Float {
        switch self {
        case .attack: 3
        case .stagger, .disarm, .script, .restoreHealth, .restoreMagicka, .boundWeapon: 1
        case .ward: 1.5
        case .paralysis: 2
        case .cloak: 5
        case .command, .banish, .turnUndead, .light: 10
        case .summon, .invisibility, .armour, .reanimate: 15
        }
    }

    /// The class of an item of this kind whose effect lasts `duration` seconds.
    func itemClass(duration: Float) -> CombatEquipmentClass {
        let isLong = duration >= Self.longSeconds
        switch self {
        case .attack: return .attack
        case .restoreHealth, .restoreMagicka: return .restore
        case .ward: return isLong ? .longWard : .protection
        case .disarm, .light: return .longEffect
        case .script: return isLong ? .longEffect : .attack
        case .paralysis:
            return duration >= Self.longParalysisSeconds ? .longEffect : .shortEffect
        case .command, .banish, .turnUndead:
            return isLong || duration <= 0 ? .longEffect : .shortEffect
        case .armour, .summon, .cloak, .invisibility, .boundWeapon, .reanimate, .stagger:
            return isLong ? .longEffect : .shortEffect
        }
    }

    var isRestore: Bool {
        self == .restoreHealth || self == .restoreMagicka
    }

    /// A fighter that flees uses only these.
    var worksInFlight: Bool {
        isRestore || self == .ward || self == .invisibility
    }

    /// The seconds before a second spell of the kind, or nil without a pause of its own. A
    /// script effect names its own.
    var pause: Float? {
        switch self {
        case .summon, .reanimate, .paralysis, .disarm: Self.pauseSeconds
        case .restoreHealth: 15
        case .restoreMagicka: 10
        default: nil
        }
    }
}

/// How an NPC uses one magic item.
nonisolated public struct CombatMagicUse: Equatable, Sendable {
    public let kind: CombatMagicKind
    /// The seconds the deciding effect lasts; 0 for a concentration spell.
    public var duration: Float
    /// The deciding effect's area, in feet.
    public var area: Float

    public init(kind: CombatMagicKind, duration: Float = 0, area: Float = 0) {
        self.kind = kind
        self.duration = duration
        self.area = area
    }
}
