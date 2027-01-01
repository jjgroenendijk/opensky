// The world seam the combat loop drives through, and the values on either side.
// One protocol, so the acceptance chain can drive the loop against a fake world.
// The runtime changes the world only through these calls and never reads a
// clock. See docs/skyrim/combat/loop.md.

public import OpenSkyActorsInterface
public import OpenSkyBehavior
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
public import OpenSkyProgressionInterface
import simd

/// How many of each transient combat object are live right now.
nonisolated public struct CombatTransientCounts: Equatable, Sendable {
    public var liveProjectiles = 0
    public var stuckProjectiles = 0
    public var activeRagdolls = 0
    public var awakeBodies = 0

    public static let none = CombatTransientCounts()

    public init(
        liveProjectiles: Int = 0,
        stuckProjectiles: Int = 0,
        activeRagdolls: Int = 0,
        awakeBodies: Int = 0
    ) {
        self.liveProjectiles = liveProjectiles
        self.stuckProjectiles = stuckProjectiles
        self.activeRagdolls = activeRagdolls
        self.awakeBodies = awakeBodies
    }
}

/// Everything `CombatLoopRuntime` needs from the session around it.
@MainActor
public protocol CombatLoopWorld: CombatGround, ScriptHitReporting, SkillUseReporting,
    SurfaceStriking
{
    /// Where the player is standing and which way they face, this frame.
    var combatPlayer: MeleeAttacker { get }

    /// Every resident actor, in `ReferenceKey` order. Actors only — the
    /// caller's filter, not the runtime's, because only the session knows what
    /// is an ACHR.
    func combatActors() -> [CombatActorObservation]

    /// The resident actor `key`, as `combatActors()` lists it.
    func combatActor(key: ReferenceKey) -> CombatActorObservation?

    /// `key`'s stored regard for the player, neutral when it carries none.
    func combatHostility(of key: ReferenceKey) -> ActorHostility

    /// Writes `key`'s regard for the player through `WorldStateStore`, so the
    /// journal, the dirty counts and the save see it.
    ///
    /// - Returns: true when stored state changed.
    @discardableResult
    func setCombatHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool

    /// Takes `amount` off `key`'s health, reporting whether it landed. The same
    /// call melee and archery make, so an NPC's blows and the player's reach
    /// health by one path.
    @discardableResult
    func applyCombatDamage(_ amount: Float, to key: ReferenceKey) -> Bool
    /// `applyCombatDamage` for one NPC blow, so the hit keeps who struck and how.
    @discardableResult
    func applyCombatBlow(_ amount: Float, to key: ReferenceKey, blow: CombatBlow) -> Bool

    /// What `key` is blocking with, or nil when it is not blocking.
    ///
    /// The player answers from the melee runtime's own guard state. Every other
    /// actor answers from its combat behavior machine, which is 16.7's second
    /// scope point: a blocked hit in either direction goes through the same
    /// pinned 15.4 formula, and neither side has a damage path of its own.
    func combatBlock(of key: ReferenceKey) -> MeleeBlockKind?

    /// What `key` blocks a blow of `attacker` with: its guard, when `attacker` stands in
    /// front of it.
    func combatBlock(of key: ReferenceKey, from attacker: ReferenceKey) -> MeleeBlockKind?
    /// The actor values of the blocker that scale its block.
    func combatBlocker(of key: ReferenceKey) -> MeleeBlocker
    /// The blocked share after the blocker's `Mod Percent Blocked` perks.
    func combatBlockPerks(_ share: Float, of key: ReferenceKey) -> Float
    /// Whether `key` wears a shield; without one it blocks less often.
    func combatWearsShield(_ key: ReferenceKey) -> Bool

    /// What `key` holds in the left hand besides a weapon: `.shield` for any `ARMO`,
    /// `.torch` for a carried light, nil for nothing.
    func combatLeftHandItem(of key: ReferenceKey) -> CombatHandType?
    /// Whether no item takes `key`'s left hand, a weapon for both hands included.
    func combatLeftHandIsEmpty(_ key: ReferenceKey) -> Bool
    /// The base rating of `key`'s worn shield, or nil without one; a bash deals damage by it.
    func combatShieldRating(of key: ReferenceKey) -> Float?
    /// What the player's melee does now, or nil in a world without it.
    func combatPlayerMelee() -> CombatPlayerMelee?

    /// The skill, sneak-attack, armour, and perk terms of `blow` on `target`.
    func combatStrike(_ blow: CombatBlow, on target: ReferenceKey) -> WeaponStrike
    /// Lands the spell a perk applies when `blow` hits `target`.
    func applyCombatHitSpell(_ blow: CombatBlow, on target: ReferenceKey)
    /// Whether the attacker's `Set Sweep Attack` perk makes `blow` hit every actor in its arc.
    func combatSweeps(_ blow: CombatBlow) -> Bool
    /// Lands the spell `target`'s perk applies when an enemy starts `blow` at it.
    func applyCombatSwingSpell(_ blow: CombatBlow, at target: ReferenceKey)
    /// What the stagger magnitude reads of `attacker`'s attack on `target`.
    func combatHitFacts(
        from attacker: ReferenceKey, on target: ReferenceKey, event: String, weaponStagger: Float
    ) -> HitReactionFacts
    /// Keeps one hit and its reaction for the readout.
    func noteCombatHitReaction(_ report: HitReactionReport)
    /// `attacker`'s race attacks, which its attack pick draws from.
    func combatAttacks(of attacker: ReferenceKey) -> [RaceAttack]
    /// `key`'s current Stamina, or nil when it has no actor values.
    func combatStamina(of key: ReferenceKey) -> Float?
    /// Pays one hit frame of `key`'s attack.
    func payCombatHitFrame(_ attack: NPCAttack, rightHand: MeleeWeaponProfile, of key: ReferenceKey)
    /// An attack's knockdown: pushes `target` down away from `source`.
    func knockDownCombatTarget(
        _ target: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
    )
    /// The Disease spell of the attack `event` starts on `attacker`, or nil.
    func combatAttackDisease(of attacker: ReferenceKey, event: String) -> ReferenceKey?
    /// `target`'s disease resistance, or nil when it has no actor values.
    func combatDiseaseResist(of target: ReferenceKey) -> Float?
    /// Gives `target` the disease. False when it already has it.
    @discardableResult
    func contractCombatDisease(_ disease: ReferenceKey, on target: ReferenceKey) -> Bool

    /// Charges `blocker` the stamina of a blocked blow with that `stagger` strength.
    func applyCombatBlockStamina(
        _ damage: MeleeDamageResult, stagger: Float, to blocker: ReferenceKey
    )

    /// What `observer` currently makes of `target`, projected from 16.6's
    /// detection pair state.
    ///
    /// The seam is observer-and-target rather than "is the player detected",
    /// because `StartCombat` may name a target that is not the player and the
    /// machine has to be told the truth about whichever one it was given.
    func combatAwareness(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> CombatAwareness

    /// `key`'s current health over its re-derived maximum, 0 through 1.
    ///
    /// A fraction rather than the two numbers, because the one decision that
    /// reads it — whether to break off — is stated as a fraction and computing
    /// it at the call site would let two callers disagree about the same actor.
    func combatHealthFraction(of key: ReferenceKey) -> Float
    /// `key`'s current `Health`.
    func combatHealth(of key: ReferenceKey) -> Float
    /// What may hit or explode near an actor soon.
    func combatDangerThreats() -> [DangerThreat]

    /// The profile `key` swings with, which sizes its reach and its damage.
    func combatWeapon(of key: ReferenceKey) -> MeleeWeaponProfile
    /// The one-handed melee weapon in `key`'s left hand, or nil.
    func combatLeftWeapon(of key: ReferenceKey) -> MeleeWeaponProfile?
    /// What `key`'s combat AI may pick from: a bow only with its arrows carried.
    func combatEquipment(of key: ReferenceKey) -> CombatEquipmentFacts
    /// Gives both of `key`'s hands what `set` names, the normal way. False when it could not.
    func holdCombatSet(_ set: CombatHeldSet, on key: ReferenceKey) -> Bool
    /// The graph event the idle tree picks for the action `name` of `key`. Nil when no idle
    /// fits.
    func combatActionEvent(_ name: String, of key: ReferenceKey) -> String?
    /// The lowercased attack events `key`'s project has clips for at these hand types, or nil
    /// while that data is not loaded.
    func combatAttackEvents(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Set<String>?
    /// How far `key`'s attack clips carry it up to their hits, for these hand types.
    func combatAttackTravel(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Float
    /// `key`'s body radius, scaled, which the melee range gate adds.
    func combatBodyRadius(of key: ReferenceKey) -> Float

    /// The numbers of `key`'s resolved CSTY combat style, or nil when it has none.
    func combatStyle(of key: ReferenceKey) -> CombatStyleTuning?
    /// True while the fight is in an interior cell.
    var combatInInterior: Bool { get }

    /// What the fighters could cast, shout, and drink, and the calls that do it.
    var combatMagic: any CombatMagicWorld { get }
    /// The weapons that lie about, and how a fighter takes one.
    var combatPickups: any CombatPickupWorld { get }
    /// What the combat groups know of their targets.
    var combatGroups: any CombatGroupWorld { get }
    /// Who sees an attack or a killing.
    var combatWitnesses: any CombatWitnessWorld { get }
    var combatSearch: any CombatSearchWorld { get }
    var combatFlight: any CombatFlightWorld { get }
    var combatPeace: any CombatPeaceWorld { get }

    /// Sends `key` walking to `point` through the NPC mover.
    /// - Returns: true when a path was found and the mover took it. False for an
    ///   unreachable point; the machine then tries another point.
    @discardableResult
    func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool
    /// The same with a pace; nil lets the mover pick its gait.
    @discardableResult
    func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?) -> Bool
    /// Gives the walk `key` already has to `point` a new pace. False when no such walk runs.
    @discardableResult
    func repaceCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace) -> Bool
    /// The same, refused when the path ends further than `tolerance` from `point`.
    @discardableResult
    func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within tolerance: Float
    ) -> Bool
    /// The point `key`'s walk heads for now, or nil when it does not walk.
    func combatPathPoint(of key: ReferenceKey) -> SIMD3<Float>?
    /// Where a combat path from `key` to `point` would end, or nil without one.
    func combatPathEnd(of key: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>?
    /// Whether a navmesh triangle holds `key`'s place.
    func combatStandsOnNavmesh(_ key: ReferenceKey) -> Bool
    /// The area `key`'s package keeps it in during a fight, or nil without one.
    func combatHoldPlace(of key: ReferenceKey) -> CombatHoldPlace?
    /// The walk and run speed of `key` before its reference scale, or nil when unknown.
    func combatWalkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds?
    /// Turns `key` in place towards `point`, such as to aim a shout.
    func turnCombatActor(_ key: ReferenceKey, toward point: SIMD3<Float>)
    /// Turns `actor` in place towards `point` outside a fight.
    func turnCombatActor(
        _ actor: CombatActorObservation, toward point: SIMD3<Float>, as turn: CombatTurn
    )
    /// Holds `key`'s head on the `target` it warns, or with `seconds` lets go after them:
    /// the target then gives way to any other look target.
    func lookCombatActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?)
    /// Where `shooter`'s arrow would meet a target at `point` moving at `velocity`, led by
    /// the arrow's speed. Nil when it carries no arrow.
    func combatAimPoint(
        of shooter: CombatActorObservation, at point: SIMD3<Float>, velocity: SIMD3<Float>
    ) -> SIMD3<Float>?
    /// Whether `key`'s race flies.
    func combatFlies(_ key: ReferenceKey) -> Bool

    /// Whether `key` is a child, whom the player's allies never pick as a target.
    func combatIsChild(_ key: ReferenceKey) -> Bool

    /// Stops `key` where it stands, which is what an actor does when it is in
    /// reach, blocking, staggered or done fighting.
    func stopCombatMovement(of key: ReferenceKey)

    /// Hands `key` back to its 16.5 package, re-selecting one immediately rather
    /// than at the next scheduled boundary. Called on the step pursuit ends,
    /// which is the milestone gate's "resume" line.
    func resumeCombatPackage(for key: ReferenceKey)

    /// Raises one census-named event on a graph: the player's when `target` is
    /// nil, otherwise that actor's.
    ///
    /// - Returns: true when a graph declared the name. An actor with no graph
    ///   attached answers false, which is how a reaction that could not be
    ///   played becomes visible in the readout instead of being assumed.
    @discardableResult
    func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool
    /// The UseWeapon package of `shooter` ended: its shots still in the air may start a fight.
    func endPackageShots(by shooter: ReferenceKey)

    /// Writes one census-named variable on the player's graph.
    func writeCombatVariable(_ value: BehaviorVariableValue, named name: String)

    /// Writes one census-named variable on an NPC's graph.
    func writeCombatActorVariable(
        _ value: BehaviorVariableValue, named name: String, on actor: ReferenceKey
    )

    /// Whether the NPC's graph took a transition on `event`, which it was sent last. Nil
    /// until its next update.
    func combatGraphTook(_ event: String, on actor: ReferenceKey) -> Bool?

    /// What the NPC's graph did with the draw or the sheathe it was sent last.
    func combatDrawClip(of: ReferenceKey, isSheathing: Bool, after: String?) -> WeaponDrawClip

    /// True while the actor plays either half of a kill move.
    func combatIsInKillMove(_ actor: ReferenceKey) -> Bool

    /// True while the actor uses furniture, or sits down or stands up.
    func combatUsesFurniture(_ actor: ReferenceKey) -> Bool

    /// The actors whose AI package holds the weapon drawn now.
    func combatPackageWeaponDrawnActors() -> Set<ReferenceKey>

    /// True while the player's weapon is drawn or on its way back to the sheath.
    var combatPlayerWeaponOut: Bool { get }

    /// The graph variable `name` of the actor, or nil when no running graph of it declares it.
    func combatActorVariable(named name: String, on actor: ReferenceKey) -> BehaviorVariableValue?

    /// The graph's `IsAttackReady`, or nil when no running graph of the actor declares it.
    func combatGraphIsAttackReady(_ actor: ReferenceKey) -> Bool?

    /// Plays one single-clip reaction on a resident actor.
    ///
    /// - Returns: true when playback took the clip. False is the honest answer
    ///   for an actor whose rig carries no such animation, and the readout says
    ///   so rather than claiming a reaction the player cannot see.
    @discardableResult
    func playCombatClip(_ clip: CombatActorClip, on key: ReferenceKey) -> Bool

    /// How many transient combat objects are live right now.
    var combatTransients: CombatTransientCounts { get }

    /// Brings each transient population back inside `limits`, oldest first.
    ///
    /// - Returns: how many of each kind were removed.
    @discardableResult
    func trimCombatTransients(to limits: CombatTransientLimits) -> CombatTransientCounts

    /// Drops every transient that cannot survive a reload: arrows in flight and
    /// ragdolls still falling. Called on save and on load, which is what makes
    /// a fight saved mid-swing resume consistently.
    func despawnCombatTransients()

    /// Tells the music director whether the player is in combat, so entering
    /// combat selects the combat MUSC and leaving it returns to the previous
    /// selection.
    func setCombatMusicActive(_ active: Bool)
    /// What `key`'s running magic effects force on it, such as Calm or Paralysis.
    func combatInfluence(of key: ReferenceKey) -> ActorMagicInfluence
    /// True while `key`'s current AI package has the Ignore Combat flag: the actor is in the
    /// fight but does nothing for it (docs/skyrim/combat/groups.md#ignore-combat).
    func combatIgnoredByPackage(_ key: ReferenceKey) -> Bool
    /// A knockdown, a kill move, or an AI that a script turned off holds `key` out of the fight.
    func combatIsHeldOut(_ key: ReferenceKey) -> Bool
    /// A complex scene slows the search for foes.
    var isCombatSceneComplex: Bool { get }
    /// `key`'s Aggression actor value: 0 unaggressive through 3 frenzied.
    func combatAggression(of key: ReferenceKey) -> Float
    /// The Confidence that decides a flight, or nil when no actor values are known.
    func combatConfidence(of key: ReferenceKey) -> Float?
    /// True when `helper`'s Assistance and its regard for `ally` make it join `ally`'s fight.
    func combatAssists(_ helper: ReferenceKey, ally: ReferenceKey) -> Bool
    /// Starts a paired kill move by `actor` on `target` in place of its swing.
    func startCombatKillMove(
        by actor: ReferenceKey, on target: ReferenceKey, damage: Float, action: String
    ) -> Bool
    /// What `key` makes of the player through factions and relationships.
    func combatReaction(toPlayerOf key: ReferenceKey) -> ActorReaction?
    /// True when `key`'s race has flags 2 `0x2` and `key` has Aggression 0 and Confidence 0:
    /// it flees, and a hit from the player while it flees puts it in the player's fight.
    func combatFleesInsteadOfFighting(_ key: ReferenceKey) -> Bool
    /// False for a ridden mount the start-combat gate refuses.
    func combatMayStart(_ key: ReferenceKey) -> Bool
    /// What `observer` makes of `target`, another actor.
    func combatReaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction?
    /// True when `observer`'s aggression and its reaction to `target` make it attack
    /// `target` on sight (`docs/skyrim/ai/hostility.md#aggression-draws-the-weapon`).
    func combatIsHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool
    /// Whether `key` is the player's follower.
    func combatIsTeammate(_ key: ReferenceKey) -> Bool
    /// Whether `IgnoreFriendlyHits` lets `key` take any number of the player's blows.
    func combatIgnoresFriendlyHits(_ key: ReferenceKey) -> Bool
    /// `key`'s Morality actor value: 0 any crime through 3 no crime.
    func combatMorality(of key: ReferenceKey) -> Float
    /// Whether `helper` counts `actor` a criminal.
    func combatCrimeStanding(of actor: ReferenceKey, judgedBy helper: ReferenceKey)
        -> CombatCrimeStanding
    /// Whether `key` polices a crime faction as a guard.
    func combatIsGuard(_ key: ReferenceKey) -> Bool
    /// Whether `key` attacks the player on sight for the player's crimes.
    func combatAttacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool
    /// `key`'s aggro radius, or nil when its AI data switches the behaviour off.
    func combatAggroRadius(of key: ReferenceKey) -> AggroRadius?
    /// `key` says its aggro radius warning line to `target`, when it has one to say now.
    func sayCombatWarning(by key: ReferenceKey, to target: ReferenceKey)
    /// `key` says its Bash combat line to `target`.
    func sayCombatBash(by key: ReferenceKey, to target: ReferenceKey)
    /// Looses an NPC's arrow. False when it has no arrow or nothing can fly.
    @discardableResult
    func fireCombatArrow(_ shot: CombatArrowShot) -> Bool
    /// Seconds from `event` to `mark` in the clip that the graph of `key` would start.
    func combatGraphSeconds(until mark: String, after event: String, on key: ReferenceKey)
        -> Float?
    /// One fixed step of the fight passed.
    func noteCombatStep(_ seconds: Float)
    /// The speed of `key`'s body now, falling included.
    func combatTargetVelocity(of key: ReferenceKey) -> SIMD3<Float>
    /// Where the spell of `aim` meets `target`, without noise. Nil without the target.
    func combatAimPoint(of aim: NPCSpellAim, at target: ReferenceKey) -> SIMD3<Float>?
    /// Where the shooter of `line` faces once the shot leaves, and where its aim lies.
    func combatShotFacing(_ line: CombatFireLine) -> CombatShotFacing
    /// Whether the shot of `line` may leave now: its target is nearer than `reach`, and then
    /// its way is free.
    func testCombatShot(_ line: CombatFireLine, within reach: Float) -> CombatShotTest
    /// Whether nothing blocks the shot `line` asks about on its way to the aim point.
    func combatLineIsClear(_ line: CombatFireLine) -> Bool
    /// Deals an NPC blow's damage to a destructible object.
    func damageCombatDestructible(_ object: ReferenceKey, amount: Float)
    /// What `key`'s combat strength is made of, or nil when the world cannot tell. `best` is
    /// the first entry of its attack list.
    func combatStrengthFacts(
        of key: ReferenceKey, best: CombatEquipmentItem?
    ) -> CombatStrengthFacts?
    /// `fArmorScalingFactor` and `fArmorBaseFactor`, for the combat strength.
    var combatArmourFactors: (scaling: Float, base: Float) { get }
}

extension CombatLoopWorld {
    public func combatGraphSeconds(
        until _: String, after _: String, on _: ReferenceKey
    ) -> Float? {
        nil
    }

    public func noteCombatStep(_: Float) {}

    public func combatTargetVelocity(of _: ReferenceKey) -> SIMD3<Float> {
        .zero
    }

    public func combatAimPoint(of _: NPCSpellAim, at _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    public func combatShotFacing(_ line: CombatFireLine) -> CombatShotFacing {
        CombatShotFacing(
            yaw: line.shooter.yaw, from: line.shooter.feet, to: line.target.feet
        )
    }

    public func testCombatShot(_ line: CombatFireLine, within _: Float) -> CombatShotTest {
        combatLineIsClear(line) ? .clear(aim: nil) : .blocked
    }

    /// A world with no strength facts gives every actor strength 0, so no music is wanted
    /// by strength.
    public func combatStrengthFacts(
        of _: ReferenceKey, best _: CombatEquipmentItem?
    ) -> CombatStrengthFacts? {
        nil
    }

    public var combatArmourFactors: (scaling: Float, base: Float) {
        (0.12, 0.03)
    }

    @discardableResult
    public func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace _: CombatPace?
    ) -> Bool {
        moveCombatActor(key, to: point)
    }

    public func turnCombatActor(_: ReferenceKey, toward _: SIMD3<Float>) {}

    public var combatPickups: any CombatPickupWorld {
        NoCombatPickups()
    }

    public func combatFlies(_: ReferenceKey) -> Bool {
        false
    }

    public func combatIsChild(_: ReferenceKey) -> Bool {
        false
    }

    public func combatLeftHandIsEmpty(_ key: ReferenceKey) -> Bool {
        combatLeftHandItem(of: key) == nil && combatLeftWeapon(of: key) == nil
    }

    /// A world that knows no gear blocks at the full chance.
    public func combatWearsShield(_: ReferenceKey) -> Bool {
        true
    }

    @discardableResult
    public func applyCombatBlow(_ amount: Float, to key: ReferenceKey, blow _: CombatBlow) -> Bool {
        applyCombatDamage(amount, to: key)
    }

    /// A session without places counts every blow as one from the front.
    public func combatBlock(
        of key: ReferenceKey, from _: ReferenceKey
    ) -> MeleeBlockKind? {
        combatBlock(of: key)
    }

    /// A search of the whole list, for a session without a lookup by key.
    public func combatActor(key: ReferenceKey) -> CombatActorObservation? {
        combatActors().first { $0.key == key }
    }
}

nonisolated extension CombatLoopWorld {
    public func combatBlocker(of _: ReferenceKey) -> MeleeBlocker {
        MeleeBlocker()
    }

    /// A session with no perks leaves the share as it is.
    public func combatBlockPerks(_ share: Float, of _: ReferenceKey) -> Float {
        share
    }

    public func combatAttacks(of _: ReferenceKey) -> [RaceAttack] {
        []
    }

    public func combatHitFacts(
        from _: ReferenceKey, on _: ReferenceKey, event _: String, weaponStagger: Float
    ) -> HitReactionFacts {
        var facts = HitReactionFacts()
        facts.weaponStagger = weaponStagger
        facts.attackStagger = 1
        return facts
    }

    public func noteCombatHitReaction(_: HitReactionReport) {}

    public func endPackageShots(by _: ReferenceKey) {}

    public func combatHealth(of _: ReferenceKey) -> Float {
        100
    }

    public func combatDangerThreats() -> [DangerThreat] {
        []
    }

    /// A session with no skills and no armour scales nothing.
    public func combatStrike(_: CombatBlow, on _: ReferenceKey) -> WeaponStrike {
        .plain
    }

    public func applyCombatHitSpell(_: CombatBlow, on _: ReferenceKey) {}

    public func applyCombatSwingSpell(_: CombatBlow, at _: ReferenceKey) {}

    /// A session with no stamina pays nothing to block.
    public func applyCombatBlockStamina(
        _: MeleeDamageResult, stagger _: Float, to _: ReferenceKey
    ) {}

    /// A session that resolves no combat styles fights with the base settings.
    public var combatInInterior: Bool {
        false
    }

    public func combatStyle(of key: ReferenceKey) -> CombatStyleTuning? {
        nil
    }

    /// A session with no magic forces no behaviour.
    public func combatInfluence(of key: ReferenceKey) -> ActorMagicInfluence {
        .none
    }

    public func combatIgnoredByPackage(_: ReferenceKey) -> Bool {
        false
    }

    public func combatIsHeldOut(_: ReferenceKey) -> Bool {
        false
    }

    public var isCombatSceneComplex: Bool {
        false
    }

    /// A session with no idle tree plays every swing.
    public func startCombatKillMove(
        by _: ReferenceKey, on _: ReferenceKey, damage _: Float, action _: String
    ) -> Bool {
        false
    }

    /// A world that tracks no hands fights with the right hand only.
    public func combatLeftWeapon(of _: ReferenceKey) -> MeleeWeaponProfile? {
        nil
    }

    /// A world without inventories keeps each fighter's weapon.
    public func combatEquipment(of _: ReferenceKey) -> CombatEquipmentFacts {
        CombatEquipmentFacts()
    }

    public func holdCombatSet(_: CombatHeldSet, on _: ReferenceKey) -> Bool {
        false
    }

    public func combatActionEvent(_: String, of _: ReferenceKey) -> String? {
        nil
    }

    public func combatAttackEvents(
        of _: ReferenceKey, right _: CombatHandType, left _: CombatHandType
    ) -> Set<String>? {
        nil
    }

    /// A world without attack clips gives no travel.
    public func combatAttackTravel(
        of _: ReferenceKey, right _: CombatHandType, left _: CombatHandType
    ) -> Float {
        0
    }

    /// A world without bodies adds no radii.
    public func combatBodyRadius(of _: ReferenceKey) -> Float {
        0
    }

    /// A session with no actor values keeps the health-fraction rule.
    public func combatConfidence(of _: ReferenceKey) -> Float? {
        nil
    }

    public func combatAssists(_: ReferenceKey, ally _: ReferenceKey) -> Bool {
        false
    }

    public func combatAggroRadius(of _: ReferenceKey) -> AggroRadius? {
        nil
    }
}

/// The player's swing and weapon, which an NPC's block loop reads.
nonisolated public struct CombatPlayerMelee: Equatable, Sendable {
    public var phase: MeleeAttackPhase
    public var kind: MeleeStrikeKind
    public var weapon: MeleeWeaponProfile
}

extension CombatLoopWorld {
    /// No race flags 2 by default, as in a test world.
    public func combatFleesInsteadOfFighting(_: ReferenceKey) -> Bool {
        false
    }

    public func combatMayStart(_: ReferenceKey) -> Bool {
        true
    }
}
