// Which carried weapon an NPC fighter holds for the distance to its target, as pure rules
// (docs/skyrim/combat/equipment.md#scores).

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// One weapon an NPC fighter carries and may hold.
nonisolated public struct CombatCarriedWeapon: Equatable, Sendable {
    public let item: FormID
    public let profile: MeleeWeaponProfile
    public let flags: Weapon.MoreFlags
    public let isEquipped: Bool
    /// The gold value, which decides a tie.
    public let value: Int64

    public init(
        item: FormID, profile: MeleeWeaponProfile, flags: Weapon.MoreFlags, isEquipped: Bool,
        value: Int64 = 0
    ) {
        self.value = value
        self.item = item
        self.profile = profile
        self.flags = flags
        self.isEquipped = isEquipped
    }

    var isRanged: Bool {
        profile.handType == .bow || profile.handType == .crossbow
    }
}

/// One weapon's score before the distance terms, and the distances it works at.
nonisolated struct CombatWeaponOption: Equatable, Sendable {
    let item: FormID
    let score: Float
    let minimum: Float
    let maximum: Float
    let isEquipped: Bool
    /// How far it strikes, without the slack in `maximum`.
    var reach: Float = .infinity
}

nonisolated enum CombatWeaponChoice {
    /// A bow or crossbow counts its speed at this share.
    static let rangedSpeedFactor: Float = 0.2
    /// `fCombatBoundWeaponDPSBonus`.
    static let boundWeaponBonus: Float = 100_000
    /// A melee weapon reaches this far past its swing reach.
    static let meleeRangeSlack: Float = 256
    /// Past this distance every weapon's score doubles.
    static let doublingDistance: Float = 1024
    /// Out of reach or too close, the score keeps this share.
    static let outOfRangeShare: Float = 0.1
    /// The held weapon may reach this much further before it counts as out of reach.
    static let heldReachSlack: Float = 384
    /// A weapon not held must stand this much further out to not count as too close.
    static let unheldCloseSlack: Float = 256
    static let heldBonus: Float = 0.1

    /// Damage times speed times the style's weight; 0 for a weapon kept out of normal combat.
    static func baseScore(_ weapon: CombatCarriedWeapon, style: CombatStyleTuning) -> Float {
        guard !weapon.flags.contains(.notUsedInNormalCombat) else { return 0 }
        let base = weapon.profile.damage * weapon.profile.speed
        let weighted = weapon.isRanged
            ? base * rangedSpeedFactor * finite(style.rangedScoreMultiplier)
            : base * finite(style.meleeScoreMultiplier)
        return weapon.flags.contains(.boundWeapon) ? weighted + boundWeaponBonus : weighted
    }

    /// The score at `distance`, with `radii` the two bodies' radii together. An option out of
    /// range past `unreachable`, the target's mark, counts as out of reach.
    static func score(
        _ option: CombatWeaponOption, distance: Float, radii: Float, unreachable: Float? = nil
    ) -> Float {
        var score = option.score
        if distance > doublingDistance {
            score *= 2
        }
        let reach = option.maximum + radii
        let farthest = reach + (option.isEquipped ? heldReachSlack : 0)
        let closest = option.minimum + radii + (option.isEquipped ? 0 : unheldCloseSlack)
        let isCutOff = unreachable.map {
            CombatUnreachableMark.isOutOfRange(
                minimum: option.minimum, reach: option.reach, distance: $0
            )
        } ?? false
        if distance > farthest || isCutOff {
            score *= outOfRangeShare * min(1, reach / max(distance, 1))
        } else if option.minimum > 0, distance < closest {
            score *= outOfRangeShare
        }
        return option.isEquipped ? score + heldBonus : score
    }

    /// The best option at `distance`; the first one wins a tie.
    static func best(
        _ options: [CombatWeaponOption], distance: Float, radii: Float, unreachable: Float? = nil
    ) -> CombatWeaponOption? {
        var best: (option: CombatWeaponOption, score: Float)?
        for option in options {
            let value = score(
                option, distance: distance, radii: radii, unreachable: unreachable
            )
            if let current = best, value <= current.score {
                continue
            }
            best = (option, value)
        }
        return best?.option
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 1
    }
}

/// When an NPC fighter chooses again, and the weapon it waits to swap in.
nonisolated public struct CombatWeaponClock: Equatable, Sendable {
    /// The fighter chooses again this often.
    public static let chooseSeconds: Float = 1
    /// A chosen weapon keeps its hand at least this long.
    public static let holdSeconds: Float = 5

    /// The first update chooses at once.
    var untilChoice: Float = 0
    /// Since the held weapon was chosen. The weapon it loaded with may change at once.
    var held: Float = .infinity
    /// The weapon to equip once the held one is put away.
    public internal(set) var pending: FormID?

    /// One step. True when a choice is due.
    mutating func advance(by seconds: Float) -> Bool {
        held += seconds
        untilChoice -= seconds
        guard untilChoice <= 0 else { return false }
        untilChoice = Self.chooseSeconds
        return held >= Self.holdSeconds
    }
}
