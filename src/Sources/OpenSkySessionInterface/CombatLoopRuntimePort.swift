public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface

/// What the world adapters use of `CombatLoopRuntime`.
public protocol CombatLoopRuntimePort: CombatControlling {
    associatedtype CombatBehaviorMachine: CombatBehaviorMachinePort
    func actionFacts(of key: ReferenceKey) -> ActorActionFacts?
    /// The aggro radius zone `key` holds the player in, or nil when it does not warn.
    func aggroZone(of key: ReferenceKey) -> AggroZone?
    /// Each actor that warns a target inside its aggro radius, with its count of warnings.
    var aggroWatches: [ReferenceKey: AggroWatch] { get }
    /// The actors that fled at once from a foe instead of a fight.
    var aggroFleers: Set<ReferenceKey> { get }
    func activity(of key: ReferenceKey) -> ActorCombatActivity
    /// Whether `key` is in a fight and acts in it. False while its package ignores combat.
    func actsInFight(_ key: ReferenceKey) -> Bool
    var behaviors: [ReferenceKey: CombatBehaviorMachine] { get }
    /// Whether a large blast of `caster`'s newest charged spell aims at the normal point.
    func castAimsNormally(by caster: ReferenceKey) -> Bool
    /// The dead body that `caster` raises with the spell in its hand.
    func corpseToRaise(by caster: ReferenceKey) -> ReferenceKey?
    func combatTarget(of key: ReferenceKey) -> ReferenceKey?
    /// How fast the body of `key` moves now, in units a second.
    func targetVelocity(of key: ReferenceKey) -> SIMD3<Float>
    /// Where the aimed spell of a fighting `caster` goes, with its lead and its noise.
    func castAimPoint(of aim: NPCSpellAim, at target: ReferenceKey, by caster: ReferenceKey)
        -> SIMD3<Float>?
    /// Whether `key` steps aside from a threat now.
    func isDodging(_ key: ReferenceKey) -> Bool
    /// The target list of `key`. Empty when it is not in combat.
    func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey>
    /// For each actor in a fight, the actors that would join one of its foes.
    func foeHelpers() -> [ReferenceKey: Set<ReferenceKey>]
    /// Every combat group with its search, for the state read.
    var groupReadouts: [CombatGroupReadout] { get }
    /// Whom each summoned or commanded actor follows.
    var commanders: [ReferenceKey: ReferenceKey] { get }
    /// Puts `actor` under `commander`. `isRaised` is true for a corpse that a spell brought back.
    func command(_ actor: ReferenceKey, by commander: ReferenceKey, isRaised: Bool)
    /// `key` takes its best weapon in hand, over the one it holds.
    func equipBestWeapon(of key: ReferenceKey)
    func dismiss(_ actor: ReferenceKey)
    /// Where an NPC's weapon is, or nil when the loop tracks no draw for `key`.
    func drawState(of key: ReferenceKey) -> WeaponDrawState?
    /// The player's recent blows on a friendly `key`.
    func friendlyHits(on key: ReferenceKey) -> Int
    /// The seconds since each of those blows, by actor, for a save.
    func friendlyHitAges() -> [ReferenceKey: [Double]]
    func restoreFriendlyHits(_ ages: [ReferenceKey: [Double]])
    /// True when `key` fights with a bow or a crossbow.
    func fightsRanged(_ key: ReferenceKey) -> Bool
    /// The NPC pairs perception tracks: the foe pairs, and each calm actor beside an
    /// ally in a fight.
    var watchedPairs: Set<CombatFoePair> { get }
    /// The actors that started the fight they are in.
    var aggressors: Set<ReferenceKey> { get }
    func hostility(of key: ReferenceKey) -> ActorHostility
    /// A loaded game lets the player yield at once.
    func forgetYield()
    var isPlayerInCombat: Bool { get }
    /// The combat groups, with their members and their targets.
    var perceptionGroups: [PerceptionGroup] { get }
    /// Every actor in a combat group that fights `target`.
    func fighters(against target: ReferenceKey) -> [ReferenceKey]
    func noteStagger(of key: ReferenceKey)
    /// The weapon of `key` fell out of its hand, so it soon looks for another one.
    func noteDisarm(of key: ReferenceKey)
    /// What `key` picks up now, or nil.
    func pickedUpItem(by key: ReferenceKey) -> CombatPickupReadout?
    /// Hands one event an NPC's graph fired to the combat loop, such as an archer's release.
    func hearGraphEvent(_ event: String, from actor: ReferenceKey)
    /// `attacker` is about to be known as the one that struck `victim`, which others may see.
    func noteAttackSeen(by attacker: ReferenceKey, on victim: ReferenceKey)
    /// The player killed `victim`, which others may see.
    func noteKillingSeen(of victim: ReferenceKey)
    /// `attacker`, an NPC or the player, struck `victim`.
    func noteHit(on victim: ReferenceKey, by attacker: ReferenceKey)
    func notePlayerHits(_ targets: [ReferenceKey], staggered: Set<ReferenceKey>)
    func phase(of key: ReferenceKey) -> CombatBehaviorPhase?
    @discardableResult func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool
    var state: CombatLoopState { get }
    /// What the last battle music decision saw: the strengths and the result.
    var musicThreat: CombatMusicThreat { get }
    var targets: [ReferenceKey: ReferenceKey] { get }
    /// One attack of a UseWeapon package outside a fight, asked for until it counts.
    func useWeapon(_ use: WeaponUse, by actor: ReferenceKey) -> WeaponUseProgress
    func endWeaponUse(by actor: ReferenceKey)
    /// Turns the guard `key` to the `intruder` it warns, and tells whether it faces it
    /// closely enough to say its line. `starts` is true for the first turn.
    @discardableResult
    func turnToWarn(_ intruder: ReferenceKey, by key: ReferenceKey, starts: Bool) -> Bool
    /// The reaction test of the aggro radius: whether `observer` regards `target` as
    /// someone it may attack.
    func wouldAttack(_ target: ReferenceKey, observer: ReferenceKey) -> Bool
}
