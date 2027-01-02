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
import OpenSkyGameData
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
    /// Seeded like the stagger roll; drawn from for the chance and the side.
    var dangerRandom = ConditionRandom(seed: 0xD0D6_E000)
    /// The actors that recoil, and what ends each recoil.
    var recoilers: [ReferenceKey: RecoilEnd] = [:]

    /// Each fighter's watch on the threat list.
    public internal(set) var dangerWatches: [ReferenceKey: CombatDangerWatch] = [:]
    var dodges: [ReferenceKey: CombatDodgeState] = [:]
    var threatList: CombatThreatList?

    /// Each archer's target track, held shot, and graph shot.
    var archers = NPCArcherState()
    var holdAreas: [ReferenceKey: CombatHoldArea] = [:]
    /// The area every fighter has round the place its fight began.
    var fightAreas: [ReferenceKey: CombatFightArea] = [:]
    /// Where the walk of each fighter's movement loop goes.
    var walkGoals: [ReferenceKey: SIMD3<Float>] = [:]
    var sightClocks: [ReferenceKey: CombatSightClock] = [:]
    /// The spells, scrolls, staffs, shout, and potion of each NPC fighter.
    var magics: [ReferenceKey: CombatFighterMagic] = [:]
    /// The weapon each NPC fighter goes to, and when it looks again.
    var pickups: [ReferenceKey: CombatPickupState] = [:]
    /// The attacks that packages make outside a fight.
    var scriptedAttacks: [ReferenceKey: ScriptedAttack] = [:]
    /// Each NPC's picked attack, the attack it keeps facing through, and its kill move seek.
    public internal(set) var swings = NPCSwingState()

    public private(set) var state = CombatLoopState.calm
    /// Each actor's machine by reference, so a read of its phase copies no machine.
    var machines: [ReferenceKey: CombatMachineBox] = [:] {
        didSet { playerGroup = nil }
    }

    /// How often the full target list of the player refused a new fight.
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
    /// Who fights beside whom, and the target list of each group.
    var groups = CombatGroupBook() {
        didSet { playerGroup = nil }
    }

    /// The attacks and killings that somebody has not judged yet.
    var pendingWitnesses: [CombatPendingWitnesses] = []
    /// What each member of a searching group does.
    var searchers: [ReferenceKey: CombatSearcher] = [:]
    /// What each fighter that flees or hides does, also behind a door.
    var escapes: [ReferenceKey: CombatEscape] = [:]
    /// The last door each actor fled through in a fight.
    var fledDoors: [ReferenceKey: CombatFledDoor] = [:]
    /// When a group last accepted a yield of the player, on the step clock.
    var acceptedYieldAt: Double?
    /// The step in which a member last looked for an unseen part. Only one does in a step.
    var searchPlanStep: Double = 0
    /// Each fighter's Confidence and threat ratio in its fight.
    var nerves: [ReferenceKey: CombatNerve] = [:]
    var nerveRandom = ConditionRandom(seed: 0xC0F1_DE4C)
    /// The step clock at which an actor whose fight just ended starts one on sight again.
    var fightRests: [ReferenceKey: Double] = [:]
    /// The battle music decision between steps (CombatLoopRuntime+Music.swift).
    var musicState = CombatMusicState()
    /// Actors that fight for a commander, keyed by actor. See `CombatAllyRule`.
    public internal(set) var commanders: [ReferenceKey: ReferenceKey] = [:]
    /// The commanded corpses, which a blow never makes angry.
    var raised: Set<ReferenceKey> = []
    /// The living actors under Frenzy, and under Calm, at the last step.
    var frenzied: Set<ReferenceKey> = []
    var calmed: Set<ReferenceKey> = []
    /// The actors in a fight whose package ignores combat.
    var bystanders: Set<ReferenceKey> = []
    /// The target each fighter chose from its group's list.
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
    /// Actors that flee at once where their aggro radius would make another attack.
    public internal(set) var aggroFleers: Set<ReferenceKey> = []
    /// What the group on the player is counted from, one entry per driven fighter.
    var groupFighters: [ReferenceKey: CombatGroupFighter] = [:]
    /// The group on the player, until a step, a machine, or a target changes it.
    var playerGroup: CombatPlayerGroup?
    /// Whom each NPC's own detection pass found.
    var scans: [ReferenceKey: CombatScan] = [:]
    /// Seconds until each NPC's next detection pass.
    var foeScanWaits: [ReferenceKey: Float] = [:]
    var foeScanRandom = ConditionRandom(seed: 0xF0E5_CA11)
    /// Each fighting NPC's target pick: the target and the seconds until it picks again.
    var targetPicks: [ReferenceKey: CombatTargetPick] = [:]
    /// The actors that started the fight they are in.
    public internal(set) var aggressors: Set<ReferenceKey> = []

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
    /// while a group lists it, or while its own list holds somebody.
    public var isPlayerInCombat: Bool {
        !groups.groups(listing: .player).isEmpty || !groups.targets(of: .player).isEmpty
    }

    /// The player searches while each group that fights it only searches.
    public func activity(of key: ReferenceKey) -> ActorCombatActivity {
        guard key == .player else {
            guard let group = groups.group(of: key) else { return .notFighting }
            return group.isSearching ? .searching : .fighting
        }
        let hunters = groups.groups(listing: .player)
        if hunters.contains(where: { !$0.isSearching }) || !groups.targets(of: .player).isEmpty {
            return .fighting
        }
        return hunters.isEmpty ? .notFighting : .searching
    }

    /// The player targets the actor the loop picked. Another actor targets whom it chose.
    public func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        guard isFighting(key) else { return nil }
        return key == .player ? state.target : targets[key] ?? groups.targets(of: key).first
    }

    /// Whether `key` fights from range: with a bow, a crossbow, a staff, or a spell.
    public func fightsRanged(_ key: ReferenceKey) -> Bool {
        FightSteps(owner: self).fightsRanged(key)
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
            stopCasts(of: key)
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
        stopCasts(of: key)
        dropGraphSwing(of: key)
        updateBehavior(of: key) { $0.park() }
    }

    /// Forgets one machine outright, for an actor that is no longer resident.
    public func retireBehavior(of key: ReferenceKey) {
        groupSteps?.leave(key)
        targets.removeValue(forKey: key)
        escapes.removeValue(forKey: key)
        dropFighterState(of: key)
    }

    /// Forgets how one fighter moves and strikes. It stays in its group with its target.
    func dropFighterState(of key: ReferenceKey) {
        guard machines.removeValue(forKey: key) != nil else { return }
        strikes.removeValue(forKey: key)
        swings.attackTracks.removeValue(forKey: key)
        swings.pickedAttacks.removeValue(forKey: key)
        swings.refusals.removeValue(forKey: key)
        swings.graphSwings.remove(key)
        attackUses.removeValue(forKey: key)
        holdAreas.removeValue(forKey: key)
        fightAreas.removeValue(forKey: key)
        pickups.removeValue(forKey: key)
        walkGoals.removeValue(forKey: key)
        sightClocks.removeValue(forKey: key)
        dangerWatches.removeValue(forKey: key)
        dodges.removeValue(forKey: key)
        archers.firingHolds.removeValue(forKey: key)
        archers.graphShots.removeValue(forKey: key)
        magics.removeValue(forKey: key)
        recoilers.removeValue(forKey: key)
        following.removeValue(forKey: key)
        weaponChoices.removeValue(forKey: key)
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
        world.noteCombatStep(Self.fixedStepSeconds)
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
            hostility: { key in
                fightsPlayerSide(key)
                    ? .hostile : hostility[key] ?? world.combatHostility(of: key)
            },
            phase: { key in
                guard
                    let phase = machines[key]?.phase, phase.isEngaged, fightsPlayerSide(key)
                else { return nil }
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

    /// `StartCombat`: makes `actor` fight `target` at once. The target is not alerted, and
    /// nobody changes how it feels.
    /// - Returns: true when `target` is on the actor's list now. False for the player as the
    ///   starter, a dead or an absent actor, and a target the actor does not accept.
    @discardableResult
    public func startCombat(_ actor: ReferenceKey, with target: ReferenceKey) -> Bool {
        guard let world else { return false }
        // The NPC on a mount that may not fight gets the call instead.
        let starter = world.combatMayStart(actor) ? actor : world.combatRider(of: actor) ?? actor
        guard
            !isKeptFromFight(starter, against: target, world: world),
            groupSteps?.startFight(starter, against: target, cause: .script) == true
        else { return false }
        record(.scriptStarted(starter))
        return true
    }

    private func isKeptFromFight(
        _ actor: ReferenceKey, against target: ReferenceKey, world: any CombatLoopWorld
    ) -> Bool {
        let targetSwims = target == .player
            ? world.combatPlayer.isSwimming
            : world.combatActor(key: target)?.isSwimming == true
        return world.combatGroups.isHelpless(actor)
            || target == .player && arrestsInstead(actor, world: world)
            || !world.combatGroups.reaches(targetThatSwims: targetSwims, actor)
    }

    /// A guard that runs an arrest package fights the player only as an enemy, or with an
    /// Aggression of 1 or more (docs/skyrim/scripting/papyrus-actor-natives.md).
    private func arrestsInstead(_ actor: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        world.combatGroups.isArrestingPlayer(actor)
            && world.combatReaction(toPlayerOf: actor) != .enemy
            && world.combatAggression(of: actor) < 1
    }

    /// `StopCombat`: ends `actor`'s fight and hands it back to its package. How it feels about
    /// anybody stays. For the player only the player's own side stops.
    /// - Returns: true when there was a fight to stop.
    @discardableResult
    public func stopCombat(_ actor: ReferenceKey) -> Bool {
        guard let world, groups.id(of: actor) != nil else { return false }
        FightSteps(owner: self).endFight(of: actor, world: world)
        record(.scriptStopped(actor))
        return true
    }

    /// `StopCombatAlarm`: `actor` stops fighting, and no group fights it any more. The
    /// player's teammates stop with the player.
    public func stopCombatAlarm(_ actor: ReferenceKey) {
        guard let world else { return }
        if actor == .player {
            for member in groups.group(of: .player)?.fighters ?? []
                where world.combatIsTeammate(member)
            {
                stopCombat(member)
            }
        }
        stopCombat(actor)
        groups.dropEverywhere(actor)
    }
}

extension CombatLoopRuntime {
    /// Every blow of the player that landed on somebody who may turn on the player for it. A
    /// hit that staggered also interrupts what the target was doing.
    public func notePlayerHits(_ targets: [ReferenceKey], staggered: Set<ReferenceKey> = []) {
        for target in targets where target != .player {
            guard FightSteps(owner: self).turnsOnPlayer(target) else { continue }
            provoke(target)
            noteHit(on: target, by: .player)
            if staggered.contains(target) {
                noteStagger(of: target)
            }
        }
    }

    /// `attacker` struck `victim`, which fights back unless it takes the attacker for a friend.
    /// The player fights back an attacker it detects.
    public func noteHit(on victim: ReferenceKey, by attacker: ReferenceKey) {
        guard let groupSteps, let world, victim != attacker else { return }
        noteCombatEvent(on: victim)
        defer { SearchSteps(owner: self, world: world).noteHit(on: victim, by: attacker) }
        guard groupSteps.isAlive(victim), groupSteps.isAlive(attacker) else { return }
        guard victim == .player else {
            groupSteps.startFight(victim, against: attacker, cause: .hit)
            return
        }
        if world.combatGroups.playerDetects(attacker) {
            groupSteps.listForPlayer(attacker)
        }
    }
}

extension CombatLoopRuntime {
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
            return type.isRanged || owner.magics[key]?.aimedAttack != nil
        }

        func stepBehavior(
            of key: ReferenceKey, inputs: CombatBehaviorInputs
        ) -> CombatBehaviorStep {
            let box = machineBox(of: key)
            CombatLoopRuntime.MachineSetup(owner: owner).retune(box, of: key)
            let wasEngaged = box.isEngaged
            let step = box.machine
                .step(seconds: CombatLoopRuntime.fixedStepSeconds, inputs: inputs)
            if wasEngaged != box.isEngaged {
                owner.playerGroup = nil
            }
            return step
        }

        /// `key`'s machine, made now when it has none.
        func machineBox(of key: ReferenceKey) -> CombatMachineBox {
            if let known = owner.machines[key] {
                return known
            }
            let made = CombatMachineBox(owner.makeMachine(for: key))
            owner.machines[key] = made
            return made
        }

        /// Ends one actor's fight: it leaves its group at once, its machine parks, it stops
        /// walking, and it goes back to its package.
        func endFight(of key: ReferenceKey, world: any CombatLoopWorld) {
            owner.groupSteps?.leave(key)
            guard owner.machines[key] != nil else { return }
            owner.stopCasts(of: key)
            owner.dropGraphSwing(of: key)
            owner.updateBehavior(of: key) { $0.park() }
            world.stopCombatMovement(of: key)
            // A bystander's package never stopped.
            if !owner.bystanders.contains(key) {
                world.resumeCombatPackage(for: key)
            }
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
                inCombat: owner.isFighting(target),
                ignoresFriendlyHits: owner.world?.combatIgnoresFriendlyHits(target) == true,
                now: owner.stepSeconds
            ) && owner.mayGetAngry(target)
        }

        func noteStagger(of key: ReferenceKey, playsClip: Bool = true) {
            var machine = owner.machines[key]?.machine ?? owner.makeMachine(for: key)
            owner.stopCasts(of: key, losesPayment: true)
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
