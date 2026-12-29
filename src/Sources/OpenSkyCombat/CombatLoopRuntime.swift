// The fight as one object: hostility (`ActorCombatState`), one behavior machine
// per hostile actor (`CombatBehaviorMachine`), combat state derived from who is
// engaged (`CombatLoopState`), reactions, transient bounds
// (`CombatTransientLimits`), and the combat-music edge. All world access goes
// through `CombatLoopWorld`. See docs/skyrim/combat/loop.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

@MainActor
public final class CombatLoopRuntime: CombatControlling {
    /// Step the fight advances on, matching the actor-value runtime's and the
    /// perception pass's so a frame drives all three the same way. 1/60 s.
    public static let fixedStepSeconds: Float = 1.0 / 60

    /// Most whole steps one `advance(by:)` runs, so a multi-second stall cannot
    /// spend a minute of fighting in a single frame. Same cap, same reason as
    /// `ActorValueRuntime.maximumStepsPerAdvance`.
    public static let maximumStepsPerAdvance = 8

    /// With this many actors fighting the player, no other joins
    /// (docs/skyrim/combat/loop.md#how-many-fight-the-player).
    static let maximumFightingPlayer = 20

    /// How many incoming hits the trace keeps.
    static let traceLimit = 16

    /// Seconds the player's damage flash decays over. An OpenSky number: the
    /// HUD hook needs a duration and no record states one.
    static let damageFlashSeconds: Float = 0.35

    public let settings: CombatSettings
    /// The cadence, block, flee and search numbers every machine runs on.
    public var behaviorSettings = CombatBehaviorSettings.standard
    /// The game settings each fight rule reads, apart from the machines' own.
    public var tuning = CombatLoopTuning()
    /// The player's blows on friends and allies, which turn hostile only past a count.
    var friendlyFire = FriendlyFire()
    /// Seconds of fixed steps run, the friendly fire clock.
    private(set) var stepSeconds: Double = 0
    /// Flee distances and the ally follow radius.
    public var combatAI = CombatAISettings.vanilla
    /// Whether the advance, range, healing, shout, and flight settings reach the machines.
    /// Off keeps OpenSky's own numbers, which the older behaviour tests pin.
    public var applyingGameSettings = false
    /// Seeded, so a fight replays; drawn from only for the `iStaggerAttackChance` roll.
    var staggerRandom = ConditionRandom()
    /// Seeded like the stagger roll; drawn from for the sample time, the chance, and the side.
    var dangerRandom = ConditionRandom(seed: 0xD0D6_E000)
    /// The actors that recoil, and what ends each recoil.
    var recoilers: [ReferenceKey: RecoilEnd] = [:]

    /// Each fighter's watch on the threat list.
    public internal(set) var dangerWatches: [ReferenceKey: CombatDangerWatch] = [:]

    /// Each archer's target track, held shot, and graph shot.
    var archers = NPCArcherState()
    var holdAreas: [ReferenceKey: CombatHoldArea] = [:]
    /// The area every fighter has round the place its fight began.
    var fightAreas: [ReferenceKey: CombatFightArea] = [:]
    /// Where the walk of each fighter's movement loop goes.
    var walkGoals: [ReferenceKey: SIMD3<Float>] = [:]
    var sightClocks: [ReferenceKey: CombatSightClock] = [:]
    /// The attacks that packages make outside a fight.
    var scriptedAttacks: [ReferenceKey: ScriptedAttack] = [:]
    /// Each NPC's picked attack, the attack it keeps facing through, and its kill move seek.
    public internal(set) var swings = NPCSwingState()

    public private(set) var state = CombatLoopState.calm
    /// Each actor's machine by reference, so a read of its phase copies no machine.
    var machines: [ReferenceKey: CombatMachineBox] = [:] {
        didSet { playerGroup = nil }
    }

    /// Hostile living actors the cap refused a machine at the last step.
    private(set) var crowdedOutCount = 0
    /// Blows the player has taken, oldest first.
    private(set) var incomingTrace: [CombatIncomingHit] = []
    private(set) var incomingHitCount = 0
    /// The HUD's damage-flash hook: 1 the step a blow lands, decaying to 0 over
    /// `damageFlashSeconds`.
    public private(set) var playerDamageFlash: Float = 0
    /// Transients removed by the caps since construction, cumulative.
    private(set) var trimmedTransients = CombatTransientCounts()
    /// Human-readable result of the last readout or script action.
    public var lastAction = CombatLoopOutcome.idle

    private(set) weak var world: (any CombatLoopWorld)?
    private var accumulator: Double = 0
    /// Targets `StartCombat` named, which engage without waiting to perceive
    /// anything and stay engaged while they cannot.
    private var forcedTargets: [ReferenceKey: ReferenceKey] = [:]
    /// Actors the player has struck that have not turned around yet. Cleared as
    /// soon as the machine is engaged, so a blow is a one-off shove into the
    /// fight rather than a standing override.
    private var provoked: Set<ReferenceKey> = []
    /// The battle music decision between steps (CombatLoopRuntime+Music.swift).
    var musicState = CombatMusicState()
    /// Actors that fight for a commander, keyed by actor. See `CombatAllyRule`.
    public internal(set) var commanders: [ReferenceKey: ReferenceKey] = [:]
    /// The commanded corpses, which a blow never makes angry.
    var raised: Set<ReferenceKey> = []
    /// The living actors under Frenzy at the last step.
    var frenzied: Set<ReferenceKey> = []
    /// Who each engaged actor fought at the last step.
    public internal(set) var targets: [ReferenceKey: ReferenceKey] = [:] {
        didSet { playerGroup = nil }
    }

    /// The hand of each actor's swing in progress, and how many swings it started.
    public internal(set) var strikes: [ReferenceKey: NPCStrikes] = [:]
    /// The places booked around each target, keyed by target.
    var places: [ReferenceKey: CombatPlaceBook] = [:]
    /// The target each fighter found no path to, keyed by fighter.
    var unreachables: [ReferenceKey: CombatUnreachableMark] = [:]
    /// When each NPC last started each attack event, lowercased, on the step clock.
    var attackUses: [ReferenceKey: [String: Double]] = [:]
    /// Allies walking back to their commander, with the point each walks to.
    public internal(set) var following: [ReferenceKey: SIMD3<Float>] = [:]
    /// The actors that warn the player by their aggro radius.
    public internal(set) var aggroWatches: [ReferenceKey: AggroWatch] = [:]
    /// The draw state of each NPC whose weapon is not away.
    public internal(set) var weaponDraws: [ReferenceKey: NPCWeaponDraw] = [:]
    /// The order the draws and the weapon choices step in, sorted again when the actors change.
    var drawOrder = CombatStepOrder()
    var choiceOrder = CombatStepOrder()
    /// What each living NPC holds, and what a change replaced with the weapon out.
    var replacedHands: [ReferenceKey: ReplacedHandTypes] = [:]
    /// Each NPC fighter's weapon choice clock and the weapon it waits to swap in.
    public internal(set) var weaponChoices: [ReferenceKey: CombatWeaponClock] = [:]
    /// NPC pairs whose observer attacks its target on sight, from the last foe scan.
    public internal(set) var foePairs: Set<CombatFoePair> = []
    /// NPC pairs an aggro radius turned into a fight: the observer attacks its target.
    var aggroFoePairs: Set<CombatFoePair> = []
    /// Actors that flee at once where their aggro radius would make another attack.
    public internal(set) var aggroFleers: Set<ReferenceKey> = []
    /// What the group on the player is counted from, one entry per driven fighter.
    var groupFighters: [ReferenceKey: CombatGroupFighter] = [:]
    /// The group on the player, until a step, a machine, or a target changes it.
    var playerGroup: CombatPlayerGroup?
    /// The pairs each NPC's own detection pass found, by observer.
    var scannedFoes: [ReferenceKey: Set<CombatFoePair>] = [:]
    /// Seconds until each NPC's next detection pass.
    var foeScanWaits: [ReferenceKey: Float] = [:]
    var foeScanRandom = ConditionRandom(seed: 0xF0E5_CA11)
    /// Each fighting NPC's target pick: the target and the seconds until it picks again.
    var targetPicks: [ReferenceKey: CombatTargetPick] = [:]
    /// The engaged actors that have the player on their target list.
    var playerListers: Set<ReferenceKey> = []
    /// The engaged actors on the player's own target list.
    var playerTargets: Set<ReferenceKey> = []
    /// Actors that fight an NPC that fights them, this step. They engage unseen.
    var retaliating: Set<ReferenceKey> = []
    /// Calm actors that joined an ally's fight against an NPC, with that NPC.
    var npcAssists: [ReferenceKey: ReferenceKey] = [:]
    /// Each calm actor beside an ally in a fight, which perception tracks so the actor
    /// helps only an ally it detects.
    public internal(set) var allyWatchPairs: Set<CombatFoePair> = []
    /// The actors that started the fight they are in.
    public internal(set) var aggressors: Set<ReferenceKey> = []
    /// Actors whose mark this fight was decided. A swing parks the machine, so a fighter
    /// re-enters combat many times in one fight.
    var markJudged: Set<ReferenceKey> = []
    /// Actors that joined an ally's fight, with that ally, until they enter combat.
    var joinedGroups: [ReferenceKey: ReferenceKey] = [:]

    public init(settings: CombatSettings, world: (any CombatLoopWorld)? = nil) {
        self.settings = settings
        self.world = world
    }

    // MARK: - Hostility

    /// `key`'s stored regard for the player.
    public func hostility(of key: ReferenceKey) -> ActorHostility {
        world?.combatHostility(of: key) ?? .neutral
    }

    /// Sets `key`'s regard for the player outright, which is what the readout
    /// toggle does.
    ///
    /// - Returns: true when stored state changed.
    @discardableResult
    public func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        guard let world else { return false }
        let changed = world.setCombatHostility(hostility, on: key)
        if hostility == .neutral {
            FightSteps(owner: self).endFight(of: key, world: world)
        }
        return changed
    }

    /// Makes `key` hostile because the player hurt it. Idempotent, so every hit path
    /// can call it.
    /// - Returns: true when this call turned the actor hostile.
    @discardableResult
    public func provoke(_ key: ReferenceKey) -> Bool {
        guard key != .player, hostility(of: key) != .hostile else { return false }
        return setHostility(.hostile, on: key)
    }

    // MARK: - Reading

    /// The player's combat state as `GetCombatState` and `IsInCombat` read it: it fights
    /// while an actor fights it or its allies.
    public var isPlayerInCombat: Bool {
        machines
            .contains {
                $0.value.isEngaged && CombatFightJoining(owner: self).fightsPlayerSide($0.key)
            }
    }

    /// The player has no machine: it fights while an actor fights it or its allies, and
    /// searches while those actors only search.
    public func activity(of key: ReferenceKey) -> ActorCombatActivity {
        guard key == .player else {
            guard let phase = machines[key]?.phase, phase.isEngaged else { return .notFighting }
            return phase == .searching ? .searching : .fighting
        }
        let engaged = machines.lazy
            .filter { CombatFightJoining(owner: self).fightsPlayerSide($0.key) }
            .map(\.value.phase).filter(\.isEngaged)
        if engaged.contains(where: { $0 != .searching }) {
            return .fighting
        }
        return engaged.isEmpty ? .notFighting : .searching
    }

    /// The player targets the actor the loop picked. Another actor targets whom it
    /// fought at the last step: the player, or an ally of the player.
    public func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        guard activity(of: key) != .notFighting else { return nil }
        return key == .player ? state.target : targets[key] ?? .player
    }

    /// Whether `key` fights from range: with a bow, a crossbow, a staff, or a spell.
    public func fightsRanged(_ key: ReferenceKey) -> Bool {
        FightSteps(owner: self).fightsRanged(key)
    }

    /// Whether `key` engages without having to perceive its target: a script
    /// called `StartCombat`, the player hit it and it has not detected the player yet,
    /// it is an ally sent at its commander's foe, or it fights back an NPC that attacks it.
    func engagesWithoutPerceiving(_ key: ReferenceKey) -> Bool {
        isSentAtPlayer(key) || retaliating.contains(key)
    }

    /// Whether a script, a blow, a joined fight, or a commander put `key` in the fight.
    func isSentAtPlayer(_ key: ReferenceKey) -> Bool {
        forcedTargets[key] != nil || provoked.contains(key) || isSentByCommander(key)
    }

    /// Whether a script named the player as `key`'s target.
    func isForcedOntoPlayer(_ key: ReferenceKey) -> Bool {
        forcedTargets[key] != nil
    }

    // MARK: - Frames

    /// Advances the fight by a wall delta, running whole fixed steps only. A zero,
    /// negative, or non-finite delta runs nothing, so a paused menu is safe.
    /// - Returns: how many whole steps ran.
    @discardableResult
    public func advance(by delta: Float) -> Int {
        guard delta.isFinite, delta > 0 else { return 0 }
        accumulator += Double(delta)
        var steps = 0
        while accumulator >= Double(Self.fixedStepSeconds), steps < Self.maximumStepsPerAdvance {
            accumulator -= Double(Self.fixedStepSeconds)
            step()
            steps += 1
        }
        accumulator = min(
            accumulator,
            Double(Self.fixedStepSeconds) * Double(Self.maximumStepsPerAdvance)
        )
        return steps
    }

    // MARK: - Persistence

    /// Drops what a reload cannot reproduce: arrows in flight, falling corpses, and
    /// every machine's phase. Hostility and actor values stay; the save holds them.
    /// Called on both sides of a save.
    public func prepareForPersistence() {
        world?.despawnCombatTransients()
        for key in machines.keys.sorted() {
            if machines[key]?.pendingCast != nil {
                world?.cancelCombatCast(by: key)
            }
            updateBehavior(of: key) { $0.park() }
        }
        swings.graphSwings = []
        playerDamageFlash = 0
        accumulator = 0
    }

    // MARK: - Internal, for the satellite

    /// A new machine for `key`, with its combat style folded into the settings.
    public func makeMachine(for key: ReferenceKey) -> CombatBehaviorMachine {
        MachineSetup(owner: self).makeMachine(for: key)
    }

    /// `key`'s resolved combat style, or nil when it has none.
    public func styleTuning(of key: ReferenceKey) -> CombatStyleTuning? {
        world?.combatStyle(of: key)
    }

    /// The bash pick found nothing for `key`'s machine.
    func cancelAttack(of key: ReferenceKey) {
        updateBehavior(of: key) { $0.cancelAttack() }
    }

    func cancelBash(of key: ReferenceKey) {
        updateBehavior(of: key) { $0.cancelBash() }
    }

    public func parkBehavior(of key: ReferenceKey) {
        if machines[key]?.pendingCast != nil {
            world?.cancelCombatCast(by: key)
        }
        dropGraphSwing(of: key)
        updateBehavior(of: key) { $0.park() }
    }

    /// Drops a charge the world refused to begin, leaving the fight running.
    func abandonCast(of key: ReferenceKey, world: any CombatLoopWorld) {
        world.cancelCombatCast(by: key)
        updateBehavior(of: key) { $0.abandonCast() }
    }

    /// Forgets one machine outright, for an actor that is no longer resident.
    public func retireBehavior(of key: ReferenceKey) {
        machines.removeValue(forKey: key)
        forcedTargets.removeValue(forKey: key)
        provoked.remove(key)
        targets.removeValue(forKey: key)
        strikes.removeValue(forKey: key)
        swings.attackTracks.removeValue(forKey: key)
        swings.pickedAttacks.removeValue(forKey: key)
        swings.refusals.removeValue(forKey: key)
        swings.graphSwings.remove(key)
        attackUses.removeValue(forKey: key)
        holdAreas.removeValue(forKey: key)
        fightAreas.removeValue(forKey: key)
        walkGoals.removeValue(forKey: key)
        sightClocks.removeValue(forKey: key)
        dangerWatches.removeValue(forKey: key)
        archers.firingHolds.removeValue(forKey: key)
        archers.graphShots.removeValue(forKey: key)
        archers.castChecks.removeValue(forKey: key)
        recoilers.removeValue(forKey: key)
        following.removeValue(forKey: key)
        weaponChoices.removeValue(forKey: key)
        CombatFightJoining(owner: self).forgetMark(of: key)
    }

    public func record(_ outcome: CombatLoopOutcome) {
        lastAction = outcome
    }

    // MARK: - Private

    /// One fixed step: every engaged actor acts, the state is re-derived, music
    /// follows the edge, the flash decays, and the caps are enforced.
    private func step() {
        guard let world else { return }
        stepSeconds += Double(Self.fixedStepSeconds)
        dropRefusedRecoils(world: world)
        let hostility = driveBehaviors(world: world)
        let roster = world.combatActors()
        let actors = Dictionary(
            roster.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        WeaponReadiness(owner: self).stepWeaponChoices(among: actors, world: world)
        WeaponReadiness(owner: self).stepHandTypes(of: roster, world: world)
        WeaponReadiness(owner: self).stepWeaponDraws(among: actors, world: world)
        ScriptedAttackSteps(owner: self, world: world).step()
        state = CombatLoopState.derive(
            actors: world.combatActors(),
            hostility: { key in hostility[key] ?? world.combatHostility(of: key) },
            phase: { key in
                guard
                    let phase = machines[key]?.phase, phase.isEngaged,
                    CombatFightJoining(owner: self).fightsPlayerSide(key) else { return nil }
                return phase
            },
            playerFeet: world.combatPlayer.feet
        )
        stepCombatMusic(world: world)
        playerDamageFlash = max(
            0, playerDamageFlash - Self.fixedStepSeconds / Self.damageFlashSeconds
        )
        FightSteps(owner: self).enforceLimits(world: world)
    }
}

extension CombatLoopRuntime {
    // MARK: - Script control (scope point 6)

    /// `StartCombat`: makes `actor` fight `target` at once.
    /// - Returns: true when the actor is now fighting. False for the player as the
    ///   aggressor, an untracked actor, or a target other than the player.
    @discardableResult
    public func startCombat(_ actor: ReferenceKey, with target: ReferenceKey) -> Bool {
        guard
            let world, actor != .player, target == .player,
            world.combatActor(key: actor)?.isDead == false else { return false }
        forcedTargets[actor] = target
        setHostility(.hostile, on: actor)
        record(.scriptStarted(actor))
        return true
    }

    /// `StopCombat`: ends `actor`'s fight and hands it back to its package,
    /// leaving its stored hostility alone — the wiki's `StopCombat` stops the
    /// fighting, and `SetRelationshipRank` is what changes how somebody feels.
    ///
    /// - Returns: true when there was a fight to stop.
    @discardableResult
    public func stopCombat(_ actor: ReferenceKey) -> Bool {
        guard let world, machines[actor]?.isEngaged == true else {
            forcedTargets.removeValue(forKey: actor)
            return false
        }
        FightSteps(owner: self).endFight(of: actor, world: world)
        record(.scriptStopped(actor))
        return true
    }
}

extension CombatLoopRuntime {
    /// Every landed melee hit the player's swing produced: provokes each target and
    /// puts it in the fight. A hit that staggered also interrupts what it was doing.
    public func notePlayerHits(_ targets: [ReferenceKey], staggered: Set<ReferenceKey> = []) {
        for target in targets where target != .player {
            guard FightSteps(owner: self).turnsOnPlayer(target) else { continue }
            provoke(target)
            provoked.insert(target)
            if staggered.contains(target) {
                noteStagger(of: target)
            }
        }
    }
}

extension CombatLoopRuntime {
    /// Records how many hostile living actors the engagement cap refused.
    func noteCrowdedOut(_ count: Int) {
        crowdedOutCount = count
    }

    /// Appends one incoming hit to the trace, trimming to the limit.
    func append(_ hit: CombatIncomingHit) {
        incomingHitCount += 1
        incomingTrace.append(hit)
        if incomingTrace.count > Self.traceLimit {
            incomingTrace.removeFirst(incomingTrace.count - Self.traceLimit)
        }
        playerDamageFlash = 1
    }
}

extension CombatLoopRuntime {
    /// `actor` joins `ally`'s fight against the player, as Assistance asks: it turns
    /// hostile and engages without first having to see the player.
    func joinFight(_ actor: ReferenceKey, assisting ally: ReferenceKey) {
        guard provoke(actor) else { return }
        provoked.insert(actor)
        joinedGroups[actor] = ally
        record(.assisted(actor, ally: ally))
    }

    /// Interrupts `key`'s attack and plays its stagger clip.
    ///
    /// A charge in the actor's hand goes with the attack: the same blow that
    /// takes a swing away takes a cast away, which is why `isAttacking` counts
    /// the casting phase.
    public func noteStagger(of key: ReferenceKey) {
        FightSteps(owner: self).noteStagger(of: key)
    }
}

extension CombatLoopRuntime {
    /// Steps the behaviour machines and ends fights.
    struct FightSteps {
        let owner: CombatLoopRuntime

        func fightsRanged(_ key: ReferenceKey) -> Bool {
            guard let type = owner.world?.combatWeapon(of: key).handType else { return false }
            return type.isRanged || type == .staff || type == .spell
        }

        func stepBehavior(
            of key: ReferenceKey, inputs: CombatBehaviorInputs
        ) -> CombatBehaviorStep {
            let box = machineBox(of: key)
            CombatLoopRuntime.MachineSetup(owner: owner).retune(box, of: key)
            let wasEngaged = box.isEngaged
            let step = box.machine
                .step(seconds: CombatLoopRuntime.fixedStepSeconds, inputs: inputs)
            let isEngaged = box.isEngaged
            if wasEngaged != isEngaged {
                owner.playerGroup = nil
            }
            if !wasEngaged, isEngaged, let world = owner.world {
                CombatFightJoining(owner: owner).noteEnteredCombat(
                    key,
                    provoked: owner.provoked.contains(key),
                    world: world
                )
            } else if wasEngaged, !isEngaged {
                CombatFightJoining(owner: owner).forgetMark(of: key)
            }
            if isEngaged, inputs.awareness.isDetected {
                owner.provoked.remove(key)
            }
            return step
        }

        /// `key`'s machine, made now when it has none.
        private func machineBox(of key: ReferenceKey) -> CombatMachineBox {
            if let known = owner.machines[key] {
                return known
            }
            let made = CombatMachineBox(owner.makeMachine(for: key))
            owner.machines[key] = made
            return made
        }

        /// Ends one actor's fight: parks its machine, stops it walking, drops any
        /// script override, and hands it back to its package.
        func endFight(of key: ReferenceKey, world: any CombatLoopWorld) {
            owner.forcedTargets.removeValue(forKey: key)
            owner.provoked.remove(key)
            CombatFightJoining(owner: owner).forgetMark(of: key)
            guard owner.machines[key] != nil else { return }
            if owner.machines[key]?.pendingCast != nil {
                world.cancelCombatCast(by: key)
            }
            owner.dropGraphSwing(of: key)
            owner.updateBehavior(of: key) { $0.park() }
            world.stopCombatMovement(of: key)
            world.resumeCombatPackage(for: key)
        }

        func enforceLimits(world: any CombatLoopWorld) {
            guard owner.tuning.limits.needsTrim(world.combatTransients) else { return }
            let removed = world.trimCombatTransients(to: owner.tuning.limits)
            owner.trimmedTransients = CombatTransientCounts(
                liveProjectiles: owner.trimmedTransients.liveProjectiles + removed.liveProjectiles,
                stuckProjectiles: owner.trimmedTransients.stuckProjectiles + removed
                    .stuckProjectiles,
                activeRagdolls: owner.trimmedTransients.activeRagdolls + removed.activeRagdolls,
                awakeBodies: owner.trimmedTransients.awakeBodies + removed.awakeBodies
            )
        }

        /// False while a friend or an ally takes the blow without fighting back.
        func turnsOnPlayer(_ target: ReferenceKey) -> Bool {
            guard owner.hostility(of: target) != .hostile else { return true }
            if
                owner.machines[target]?.phase == .fleeing,
                owner.world?.combatFleesInsteadOfFighting(target) == true
            {
                return true
            }
            return owner.friendlyFire.noteHit(
                on: target, reaction: owner.reactionToBlow(target),
                inCombat: owner.machines[target]?.phase.isEngaged == true,
                ignoresFriendlyHits: owner.world?.combatIgnoresFriendlyHits(target) == true,
                now: owner.stepSeconds
            ) && owner.mayGetAngry(target)
        }

        func noteStagger(of key: ReferenceKey, playsClip: Bool = true) {
            var machine = owner.machines[key]?.machine ?? owner.makeMachine(for: key)
            if machine.pendingCast != nil {
                owner.world?.cancelCombatCast(by: key)
            }
            guard machine.stagger() else { return }
            owner.machines[key] = CombatMachineBox(machine)
            if playsClip {
                owner.world?.playCombatClip(.stagger, on: key)
            }
        }
    }
}

extension CombatLoopRuntime {
    /// Each NPC fighter's weapon: when it draws, which one it chooses, and the hand type
    /// its graph reads.
    struct WeaponReadiness {
        let owner: CombatLoopRuntime
    }
}

/// How actors join a fight: aggro radii, foe scans, assistance, and the aggressor marks.
struct CombatFightJoining {
    let owner: CombatLoopRuntime
}
