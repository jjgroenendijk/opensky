// An attack that a UseWeapon package asks for outside a fight
// (docs/skyrim/ai/use-weapon-procedure.md).

public import OpenSkyFormatsESM

/// The switches of the UseWeapon procedure that change each attack.
nonisolated public struct WeaponUseOptions: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let alwaysHits = Self(rawValue: 1)
    public static let dealsNoDamage = Self(rawValue: 2)
    public static let holdsWhenBlocked = Self(rawValue: 4)
    /// A bow stays drawn, and a melee attacker never swings.
    public static let aimsOnly = Self(rawValue: 8)
    public static let powerAttacksOnly = Self(rawValue: 16)
    /// "Allow Combat Start on hit?" is off: no fight, no crime, and no reaction follow the
    /// hit. Scripts and the kill still name the attacker.
    public static let startsNoFight = Self(rawValue: 32)
}

/// One attack on any reference, actor or not.
nonisolated public struct WeaponUse: Equatable, Sendable {
    public var target: ReferenceKey
    /// Where the target is aimed at.
    public var aim: SIMD3<Float>
    public var options: WeaponUseOptions

    public init(target: ReferenceKey, aim: SIMD3<Float>, options: WeaponUseOptions = []) {
        self.target = target
        self.aim = aim
        self.options = options
    }
}

nonisolated public enum WeaponUseProgress: Equatable, Sendable {
    /// The actor draws, turns, or swings: ask again.
    case goesOn
    /// The attack reached its hit or its shot.
    case counted
}
