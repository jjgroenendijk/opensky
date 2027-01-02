// The actor, magic, progression, and crime families of the Papyrus world bridge.
// Each member stays optional: a nil member is a session without that runtime, and
// its natives refuse, which differs from a wired member that answers nil.

public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

/// The `Actor` native collaborators. See `PapyrusWorldStateBridgeActors.swift`.
public struct PapyrusActorNatives {
    public var actorValueRuntime: (() -> (any ActorValueAccess)?)?
    /// The navmesh tilt of a tilting race after a script move: actor, position, heading.
    public var navmeshTilt: ((ReferenceKey, SIMD3<Float>, Float) -> SIMD2<Float>)?
    public var ragdollRuntime: (() -> (any DeathReporting)?)?
    /// Notes a kill of an actor whose death is held. False when nothing holds the death.
    public var tryHeldDeath: ((ReferenceKey) -> Bool)?
    /// The combat loop behind `StartCombat`, `StopCombat` and `IsInCombat`.
    public var combatRuntime: (() -> (any CombatControlling)?)?
    /// A `StartCombat` against the player ends a running sleep or wait.
    public var stopPlayerRest: (() -> Void)?
    /// `StopCombat` and `StopCombatAlarm` end the anger a caught pickpocket left.
    public var endAlert: ((ReferenceKey) -> Void)?
    /// `StopCombat` also makes the actor forget the crimes it saw.
    public var forgetSeenCrimes: ((ReferenceKey) -> Void)?
    /// `StopCombatAlarm` on the player: whoever knows its crimes drops them.
    public var markBeingArrested: (() -> Void)?
    /// `Reset` removes the crimes against the actor.
    public var forgetCrimes: ((ReferenceKey) -> Void)?
    /// A reset dropped the actor's changed inventory.
    public var inventoryWasReset: ((ReferenceKey) -> Void)?
    /// Fades a loaded body out over the seconds and then runs the closure. False for an actor
    /// that is not loaded; the closure does not run then.
    public var fadeOutBody: ((ReferenceKey, Float, @escaping () -> Void) -> Bool)?
    /// Drops the closure of a body that fades out, and fades the actor in again.
    public var fadeBodyBackIn: ((ReferenceKey) -> Void)?
    /// How far each fading body has faded out, 0 to 1.
    public var fadedShares: (() -> [ReferenceKey: Float])?
    /// Drops every fade, and starts the ones of a loaded save at the given shares.
    public var replaceFades: (([ReferenceKey: Float]) -> Void)?
    /// Whether a boss reference is enabled, with its enable parents, for the boss check
    /// of a location. Nil counts every boss as enabled.
    public var isBossEnabled: ((ReferenceKey) -> Bool)?
    /// Where one actor's weapon is, or nil when this session observes no draw state for it.
    public var weaponDrawState: ((ReferenceKey) -> WeaponDrawState?)?

    public init() {}
}

/// The spell natives' collaborators.
public struct PapyrusMagicNatives {
    /// The spellbook and cast loop.
    public var casterRuntime: (() -> (any SpellCasting)?)?
    /// The spells an actor has from its record and its race, which no script takes away.
    public var recordSpells: ((ActorValueHolder) -> Set<ReferenceKey>)?
    /// The effects of the abilities and diseases an actor carries.
    public var carriedSpells: (() -> (any CarriedSpellControl)?)?
    /// Takes the spell of a shout that has not fired yet.
    public var interruptVoice: ((ReferenceKey) -> Bool)?
    /// The inventory a readied spell takes its hand from, so the weapon there goes.
    public var inventoryHolder: ((ReferenceKey) -> InventoryHolder?)?
    /// Whether a summon or a raised corpse serves a caster now.
    public var isCommandedActor: ((ReferenceKey) -> Bool)?
    /// One dispel over the session's `ActiveEffectRuntime` value, with the write-back;
    /// answers how many effects went.
    public var dispelEffects: ((ActorValueHolder, @escaping (ActiveEffect) -> Bool) -> Int)?
    /// An actor activated something, which ends its Invisibility and Etherealize.
    public var breakConcealment: ((ReferenceKey) -> Void)?
    /// The casts of `Spell.Cast`, `RemoteCast`, `Scroll.Cast`, and `DoCombatSpellApply`.
    public var scriptCasts: (() -> (any ScriptedSpellCasting)?)?
    /// `Spell.Preload` with true, `Spell.Unload` with false.
    public var holdSpellArt: ((ReferenceKey, Bool) -> Void)?
    /// `Actor.TrapSoul`: the victim, then the caster; answers whether a gem filled.
    public var trapSoul: ((ReferenceKey, ReferenceKey) -> Bool)?

    public init() {}
}

/// Perks, skills, and perk points, each over a value the controller owns.
public struct PapyrusProgressionNatives {
    /// One perk grant or removal, with the ability reconcile; answers whether the set changed.
    public var mutatePerks: ((PapyrusPerkMutation, ReferenceKey, ReferenceKey) -> Bool)?
    /// The perks one actor owns, or nil when this session runs no perk runtime.
    public var perkOwnership: ((ReferenceKey) -> Set<ReferenceKey>?)?
    /// One scripted skill advance; answers whether the skill took it.
    public var advanceSkill: ((PapyrusSkillAdvance, Int32, Float) -> Bool)?
    /// Applies a delta to the player's perk points and returns the pool; zero reads it.
    public var modifyPerkPoints: ((Int) -> Int?)?

    public init() {}
}

/// Crime, arrest, and barter.
public struct PapyrusCrimeNatives {
    public var crimeReporter: (() -> (any CrimeReporting)?)?
    /// The four alarms. Nil without a crime runtime.
    public var scriptAlarms: (() -> (any CrimeScriptAlarms)?)?
    /// The player is about to be known as the one that attacked an actor.
    public var noteAttackSeen: ((ReferenceKey) -> Void)?
    /// Arrest outcomes for `CanPayCrimeGold`, `PlayerPayCrimeGold` and `SendPlayerToJail`.
    /// The session owns them, because a sentence moves the clock and the player.
    public var arrestSession: (() -> (any CrimeArrestSession)?)?
    /// Opens the barter menu for `Actor.ShowBarterMenu`, with the readout line.
    public var showBarterMenu: ((ReferenceKey) -> (opened: Bool, text: String)?)?

    public init() {}
}
