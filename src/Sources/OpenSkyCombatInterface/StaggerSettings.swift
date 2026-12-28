// The stagger chance, its strength and limits, and the disarm perk chances, from the `fStagger*`,
// `iStaggerAttackChance`, and `iPerk*DisarmChance` settings. `HitReactionRule` holds
// the rule (docs/skyrim/combat/hit-reactions.md).

import Foundation
public import OpenSkyGameData

nonisolated public struct StaggerSettings: Equatable, Sendable {
    /// `iStaggerAttackChance`: percent chance that a hit with a magnitude staggers.
    public var attackChance = 50
    /// `bPlayerAlwaysStaggered`: a hit with a magnitude staggers the player with no roll.
    public var playerAlwaysStaggered = true
    /// `fStaggerMaxDuration`: the longest an actor counts as staggered, in seconds.
    public var maxDuration: Float = 3
    /// `fStaggerPlayerMassMult`: how much heavier a normal hit takes the player's `Mass`.
    public var playerMassMult: Float = 2.5
    /// `fStaggerMassOffsetBase`: a `Mass` above this lowers the strength.
    public var massOffsetBase: Float = 2.1
    /// How much each point of `Mass` above the offset takes. A program default.
    public static let massOffsetMult: Float = 0.15
    /// `fStaggerBlockAttackShieldMult` and `fStaggerBlockAttackShieldBase`: the share of the
    /// guard's armour that a block takes off the strength.
    public var blockShieldMult: Float = 0.001
    public var blockShieldBase: Float = 0.01
    /// `fStaggerBlockMult` and `fStaggerBlockBase`: the same for the target's `Block`.
    public var blockSkillMult: Float = 0.005
    public var blockSkillBase: Float = 0.001
    /// `fStaggerMin`: the least strength a block leaves.
    public var minimum: Float = 0
    /// `fStaggerBlockingMult`: what a bash keeps of its strength on a target that blocks.
    public var blockingMult: Float = 0
    /// `fJogInterpolationBetweenWalkAndRun`: how far a jog lies from walk to run.
    public var jogInterpolation: Float = 0.65
    /// `iPerkAttackDisarmChance` and `iPerkBlockDisarmChance`: percent chance that a
    /// disarm spell of `Apply Combat Hit Spell` or `Apply Bashing Spell` takes the weapon.
    public var attackDisarmChance = 50
    public var blockDisarmChance = 50

    /// `fCombatHitConeAngle`: how far to either side of its heading an actor can block, in
    /// degrees.
    public var hitCone: Float = 35

    /// A target runs from this share of the way from its walk speed to its run speed.
    public var runningShare: Float {
        (1 + jogInterpolation) / 2
    }

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("iStaggerAttackChance", into: &settings, \.attackChance)
        store.read("bPlayerAlwaysStaggered", into: &settings, \.playerAlwaysStaggered)
        store.read("fStaggerMaxDuration", into: &settings, \.maxDuration)
        store.read("fStaggerPlayerMassMult", into: &settings, \.playerMassMult)
        store.read("fStaggerMassOffsetBase", into: &settings, \.massOffsetBase)
        store.read("fStaggerBlockAttackShieldMult", into: &settings, \.blockShieldMult)
        store.read("fStaggerBlockAttackShieldBase", into: &settings, \.blockShieldBase)
        store.read("fStaggerBlockMult", into: &settings, \.blockSkillMult)
        store.read("fStaggerBlockBase", into: &settings, \.blockSkillBase)
        store.read("fStaggerMin", into: &settings, \.minimum)
        store.read("fStaggerBlockingMult", into: &settings, \.blockingMult)
        store.read("fJogInterpolationBetweenWalkAndRun", into: &settings, \.jogInterpolation)
        store.read("fCombatHitConeAngle", into: &settings, \.hitCone)
        store.read("iPerkAttackDisarmChance", into: &settings, \.attackDisarmChance)
        store.read("iPerkBlockDisarmChance", into: &settings, \.blockDisarmChance)
        return settings
    }
}
