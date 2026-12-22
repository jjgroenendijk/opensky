public import OpenSkyCombatInterface

/// The game settings the fight rules read: caps, Block experience, stagger, bash, and dodge.
nonisolated public struct CombatLoopTuning: Equatable, Sendable {
    /// Ceilings on everything the fight spawns.
    var limits = CombatTransientLimits.standard
    /// The Block experience of a blow the player blocks.
    var skillUses = MeleeSkillUseSettings.vanilla
    /// Stagger strength and chance of an NPC blow.
    public var staggers = StaggerSettings.vanilla
    /// The bash reach and bash damage ranges an NPC's bash uses.
    var powerAttacks = PowerAttackSettings.vanilla
    /// The `fCombatDodge*` numbers a fighter sidesteps a threat by.
    public var danger = DangerSettings.vanilla
    /// How often an actor warns a stranger inside its aggro radius.
    var warnings = AggroWarningSettings.vanilla
}
