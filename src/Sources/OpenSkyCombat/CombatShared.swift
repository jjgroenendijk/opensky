// The state `CombatCoordinator` and its parts share. The parts are small values over
// it, so each reads the runtimes and settings without holding the coordinator.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

/// The world, the runtimes, the settings, and what one frame step collects.
final class CombatShared {
    let world: any CombatWorld
    let items: ItemDefinitionStore?
    let explosions: ExplosionRuntime
    let perks: CombatPerkTerms
    let impacts: MeleeImpactResolver?
    var melee: MeleeCombatRuntime?
    var archery: ArcheryRuntime?
    var loop: CombatLoopRuntime?
    /// The start-combat gate's facts for a ridden mount; nil for any other actor.
    var riddenMountGate: RiddenMountGateRead = { _ in nil }
    let difficultySettings: DifficultySettings
    let combatSettings: CombatSettings
    let weaponDamage: WeaponDamageSettings
    let powerAttacks: PowerAttackSettings
    let stamina: StaminaSettings
    let staggers: StaggerSettings
    let falls: FallDamageSettings
    let pain: PainSettings
    let combatAI: CombatAISettings
    var difficulty = DifficultyLevel.default
    /// What this step asked of the app. A frame step returns and empties it.
    var pendingCommands: [CombatCommand] = []
    /// The stuck arrows this coordinator spawned, so a reset removes only those.
    var stuckKeys: Set<ReferenceKey> = []
    var playerStruckTarget: ReferenceKey?
    var lastFall: FallOutcome?
    var isTimeSlowed = false
    var usesTemperament = true
    var allowsActorCasting = true
    var appliesCombatGameSettings = false
    var actorCastCount = 0
    /// Seconds each caster still waits before it casts a spell with a Script effect.
    var scriptSpellWaits: [ReferenceKey: Float] = [:]
    /// Where each attacker held its weapons at its last `preHitFrame`, by hand.
    var grips: [ReferenceKey: [MeleeStrikeHand: SIMD3<Float>]] = [:]
    var painWaits = PainWaits()
    /// The last pain reactions, newest last, for the `state player` read.
    var painReactions: [PainReaction] = []
    /// The last hits and their reactions, oldest first, for the readout.
    var hitReactions: [HitReactionReport] = []

    func note(_ report: HitReactionReport) {
        hitReactions.append(report)
        hitReactions.removeFirst(max(0, hitReactions.count - 8))
    }

    /// Draws an NPC archer's aim noise and spread.
    var archeryRandom = ConditionRandom()
    /// Draws the blood sprayed around a hit on a body part.
    var bloodRandom = ConditionRandom()
    /// The last release check of a player's ranged kill cam, for `state projectiles`.
    var lastKillCamCheck: ProjectileReadout.KillCamCheck?

    init(world: any CombatWorld, data: CombatSessionData?, explosions: ExplosionRuntime) {
        self.world = world
        self.explosions = explosions
        items = data?.items
        impacts = data?.impacts
        difficultySettings = data?.difficulty ?? .synthetic
        combatSettings = data?.combat ?? .synthetic
        weaponDamage = data?.weaponDamage ?? .vanilla
        powerAttacks = data?.powerAttacks ?? .vanilla
        stamina = data?.stamina ?? .vanilla
        staggers = data?.staggers ?? .vanilla
        combatAI = data?.combatAI ?? .vanilla
        falls = data?.falls ?? .vanilla
        pain = data?.pain ?? .vanilla
        perks = CombatPerkTerms(world: world, items: data?.items, staggers: staggers)
        perks.unarmedCriticalMult = weaponDamage.unarmedCriticalMult
    }

    var strikes: CombatShared.CombatStrikes {
        CombatShared.CombatStrikes(shared: self)
    }

    var damage: CombatShared.CombatDamage {
        CombatShared.CombatDamage(shared: self)
    }

    var gear: CombatShared.CombatGear {
        CombatShared.CombatGear(shared: self)
    }

    /// The player's place, or the origin facing +Y before the world places one.
    var meleeAttacker: MeleeAttacker {
        world.playerAttacker ?? MeleeAttacker(key: .player, feet: SIMD3<Float>(), facing: 0)
    }
}
