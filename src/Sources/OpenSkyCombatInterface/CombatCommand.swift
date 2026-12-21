public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import simd

/// One change to the world outside the combat domain.
nonisolated public enum CombatCommand: Equatable, Sendable {
    case showNotification(String)
    /// A notice line that plays an interface sound, by `SNDR` editor ID.
    case showSoundNotification(String, sound: String)
    /// The impact sound and visual effect of a melee or projectile hit.
    case playImpact(ResolvedMeleeImpact, at: SIMD3<Float>)
    /// A projectile of `owner` landed or exploded: observers near it may hear it.
    /// `level` is the record's sound level: 0 loud, 1 normal, 2 silent, 3 very loud.
    case detectionEvent(owner: ReferenceKey, level: UInt32?, at: SIMD3<Float>)
    /// Drops every stored change for the reference, which removes a spawned one.
    case removeReference(ReferenceKey)
    case resetRagdolls
    case setCombatMusic(active: Bool)
    /// The player began a swing or loosed an arrow while no one fights it, which a
    /// witness may comment on.
    case playerAttackedOutsideCombat(CombatWeaponUse)
    /// An attack drew blood: screen blood on a struck player, blood on a melee weapon.
    case drewBlood(CombatHitRecord, target: ReferenceKey)
    /// Blood sprayed around a hit: the impact's decal alone, on a world surface.
    case placeBloodDecal(Impact, at: SIMD3<Float>, normal: SIMD3<Float>)
    /// A hit on an actor with no impact data of its own: the default blood effects.
    case showDefaultBlood(on: ReferenceKey, at: SIMD3<Float>, melee: Bool)
    /// A projectile left with a muzzle flash: its `NAM1` model and light at the launch.
    case muzzleFlash(ProjectileVisuals, at: SIMD3<Float>, along: SIMD3<Float>)
    /// A beam projectile left `shooter`: its model shows from the hand, `length` long.
    case beamLaunched(
        ProjectileVisuals, shooter: ReferenceKey, at: SIMD3<Float>, along: SIMD3<Float>,
        length: Float
    )
    /// `shooter` fired `weapon` at `position`: its fire sound and a detection event.
    case weaponFired(FormID, by: ReferenceKey, at: SIMD3<Float>, firstPerson: Bool)
    /// The player's shot `projectile` will kill `target`, and a kill cam follows it.
    case rangedKillCam(projectile: Int, target: ReferenceKey)
    /// The player loosed an arrow; `power` below 1 is a dud.
    case playerBowShot(weapon: FormID?, ammunition: FormID?, power: Float)
    /// Raises the misc stat with this name by one.
    case incrementStat(String)
    /// The player swung or fired this `WEAP`: one use for Favorite Weapon.
    case playerUsedWeapon(FormID)
    /// A spell projectile's impact places its `IPCT` hazard, a load-order `HAZD`.
    case placeLaunchedHazard(FormID, at: SIMD3<Float>, launch: HazardLaunch)
    /// The player's screen flash and rumble, or an NPC's Hit line.
    case painReaction(PainReaction)
    /// A weapon hit on the player starts `GetHit`, centred on `attacker`; nil for a blocked
    /// hit (docs/skyrim/rendering/image-space.md#blur-effects).
    case playerHit(attacker: ReferenceKey?, strength: Float)
    /// The player's own blow, not a projectile, landed on another actor.
    case playerStruck(blocked: Bool)
}

/// What the player did with a weapon outside a fight.
nonisolated public enum CombatWeaponUse: Equatable, Sendable {
    case swing
    case shot
}
