// One actor's combat mind, as a pure value over a fixed step. Each step it
// checks, in order: target still there, hurt enough to flee, target still seen,
// close enough to swing. No clock: the block roll draws from a `ConditionRandom`
// seeded from the `ReferenceKey`. It asks the NPC mover for movement through
// `CombatMovementCommand` rather than writing positions.
// See docs/skyrim/combat/behavior.md.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyMagicInterface
import simd

/// The decision layer for one actor in one fight.
nonisolated public struct CombatBehaviorMachine: Equatable, Sendable {
    public internal(set) var settings: CombatBehaviorSettings
    /// Seconds until the settings are worked out again from the style.
    var untilRetune = Self.retuneSeconds

    public private(set) var phase = CombatBehaviorPhase.idle
    /// Seconds spent in the current phase.
    private(set) var phaseSeconds: Float = 0
    /// Fights entered, attacks started, contact steps reached, guards raised and
    /// searches begun since construction. The readout reads all five; the first
    /// two differ only by an attack a stagger interrupted before it connected.
    public private(set) var fightCount = 0
    private(set) var attackCount = 0
    private(set) var contactCount = 0
    var blockCount = 0
    private(set) var searchCount = 0
    /// Casts begun since construction, which differs from casts released by the
    /// ones a stagger or a retreat interrupted.
    private(set) var castCount = 0

    /// The spell being charged right now, or nil when nothing is. Readable so
    /// the runtime can drop the cast behind a stagger or a park, which happen
    /// outside `step(seconds:inputs:)`.
    public internal(set) var pendingCast: CombatSpellOption?

    /// Seeded per actor, drawn from only for the block roll.
    var random: ConditionRandom
    /// Seconds since the last movement command, so a chase re-paths on the
    /// stated interval rather than every step.
    var secondsSinceCommand: Float = 0
    /// The out-of-reach cast roll, made once per approach so a chase does not
    /// re-roll every step until it casts.
    var approachCasts: Bool?
    /// The air, perch, and ground stages of a flying actor's fight.
    public internal(set) var flight = CombatFlightCycle()
    /// Seconds until the actor may shout again.
    var shoutCooldown: Float = 0
    /// True through a recovery whose next swing follows at once: `GetAttackState` 4.
    private(set) var chainsNextAttack = false
    /// Swings so far in the current chain.
    private(set) var comboSwings = 0
    /// Seconds since this archer last loosed a shot, for its shot chance.
    var secondsSinceShot: Float = .infinity
    /// How long the current bow attack holds its full draw.
    var drawHold: Float = 0
    /// Seconds into the spacing phase at which the next attack roll is due.
    var nextAttackRoll: Float = 0
    /// The back off, circle, and fall back moves while spacing.
    var closeMoves = CombatCloseMoveLoop()
    /// The block, block attack, and bash rolls of a styled actor.
    var blockLoop = CombatBlockLoop()
    /// The surround, distant circle, and strafe moves of a styled actor.
    var paths = CombatPathMoves()
    /// The stalk and flank moves of a style with the flanking flag.
    var flankLoop = CombatFlankLoop()
    /// Seconds since the fighter last lost health, which its advance radii read.
    var secondsSinceDamaged: Float = .infinity
    var lastHealthFraction: Float?
    /// The approach under way, whose pace the timers work out again.
    var pacedMove: CombatPacedMove?
    /// How long a stagger that the actor's graph plays may last at most. Nil without a
    /// graph: the stagger then lasts as long as its clip.
    var staggerHold: Float?
    /// Where the swing is that the actor's graph plays. Nil without a graph: timers then
    /// place its contact and its end.
    var graphSwing: CombatGraphSwing?
    /// The hand whose roll passed, for an actor that rolls per hand. It keeps through a combo.
    var attackHand: MeleeStrikeHand?

    public init(settings: CombatBehaviorSettings = .standard, seed: UInt64) {
        self.settings = settings
        random = ConditionRandom(seed: seed)
    }

    /// Whether this actor counts as being in the fight.
    public var isEngaged: Bool {
        phase.isEngaged
    }

    /// Advances by exactly one fixed step and reports what it did.
    ///
    /// A cast in flight is dropped in exactly one place: here, whenever a step
    /// left the casting phase without releasing. Fleeing, losing the target and
    /// giving up all reach that line, so no exit has to remember to clean up
    /// after a charge it did not start.
    mutating func step(seconds: Float, inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard seconds > 0, seconds.isFinite else { return unchanged() }
        phaseSeconds += seconds
        secondsSinceCommand += seconds
        secondsSinceShot += seconds
        shoutCooldown = max(0, shoutCooldown - seconds)
        blockLoop.tick(seconds)
        paths.tick(seconds)
        flankLoop.tick(seconds)
        advanceFlight(seconds: seconds, inputs: inputs)
        noteHealth(inputs.healthFraction, seconds: seconds)
        var step = pacing(advance(inputs), inputs: inputs, seconds: seconds)
        // A released cast cleared `pendingCast` itself, so what is left here is
        // exactly a charge the machine walked away from.
        step.cancelledCast = pendingCast != nil && phase != .casting
        pendingCast = phase == .casting ? pendingCast : nil
        return step
    }

    private mutating func advance(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard inputs.isTargetAlive else {
            return phase.isEngaged ? endPursuit() : unchanged()
        }
        switch phase {
        case .idle, .disengaged: return advanceWaiting(inputs)
        case .staggered: return advanceStaggered()
        case .fleeing: return advanceFleeing(inputs)
        case .searching: return advanceSearching(inputs)
        default: return advanceFighting(inputs)
        }
    }

    /// Interrupts whatever is in flight, as the graph's stagger does. An actor that
    /// was not fighting is engaged afterwards: being struck reveals the attacker.
    /// - Returns: true when the machine entered a stagger, so a caller asks for a
    ///   clip only when there is one to play.
    @discardableResult
    public mutating func stagger() -> Bool {
        guard phase != .staggered else { return false }
        staggerHold = nil
        if !phase.isEngaged {
            fightCount += 1
        }
        pendingCast = nil
        enter(.staggered)
        return true
    }

    /// Ends the fight outright without touching the counts, for `StopCombat`
    /// and for an actor whose cell unloaded.
    public mutating func park() {
        pendingCast = nil
        enter(.idle)
        secondsSinceCommand = 0
        flight.reset()
    }

    // MARK: - Waiting

    /// Not in a fight: engage when the target is perceived or a script says so.
    /// Hostility itself is still entered only by a blow, the readout, or a script. An
    /// actor under the flee threshold does not start a fight. A frightened actor
    /// "will not flee until combat begins", and then runs at once. Any other actor whose
    /// Confidence breaks it off starts the fight first and flees on the next step.
    private mutating func advanceWaiting(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        let isAfraid = inputs.influence.flees || inputs.fleesAtOnce
        guard
            inputs.mayStartCombat,
            isAfraid || inputs.temperament != nil || !inputs.shouldFlee(settings: settings),
            inputs.isForced || inputs.awareness.isDetected else { return unchanged() }
        fightCount += 1
        flight.reset()
        if isAfraid {
            return enterFlee(inputs)
        }
        enter(.approaching)
        var step = approach(inputs)
        step.startedFight = true
        return step
    }

    // MARK: - Fighting

    /// Approaching, spacing, blocking or attacking: the phases that mean "I
    /// have my target and I am working on it".
    private mutating func advanceFighting(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        if inputs.shouldFlee(settings: settings) {
            return enterFlee(inputs)
        }
        if !inputs.awareness.isDetected, !inputs.isForced {
            return enterSearch(inputs)
        }
        if inputs.flies, flight.stage != .ground, phase.isWaitingToAttack {
            return advanceAirborne(inputs)
        }
        switch phase {
        case .approaching: return advanceApproaching(inputs)
        case .spacing: return advanceSpacing(inputs)
        case .blocking: return advanceBlocking(inputs)
        case .casting: return advanceCasting(inputs)
        case .windup: return advanceWindup()
        case .contact:
            enter(.recovery)
            chainsNextAttack = graphSwing == nil && rollsChain(inputs)
            return unchanged()
        case .recovery:
            return advanceRecovery(inputs)
        default: return unchanged()
        }
    }

    /// Closing: a caster that is already in range of something it can pay for
    /// casts from where it stands rather than walking into sword reach first,
    /// which is the one decision that makes a mage read as a mage.
    private mutating func advanceApproaching(
        _ inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        guard inputs.distance > inputs.strikingDistance(settings: settings)
        else { return enterSpacing() }
        if let special = startSpecialCast(inputs) {
            return special
        }
        if let option = inputs.castableSpell(settings: settings), castsFromRange(inputs) {
            return backOff(inputs) ?? startCast(option)
        }
        if let flanking = advanceFlanking(inputs) {
            return flanking
        }
        if let outOfRange = advanceOutOfRange(inputs) {
            return outOfRange
        }
        guard secondsSinceCommand >= approachInterval else { return unchanged() }
        return approach(inputs)
    }

    private mutating func advanceSpacing(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard
            inputs.distance <= inputs.holdDistance(settings: settings)
            || closeMoves.holdsPosition(now: phaseSeconds)
        else {
            enter(.approaching)
            return approach(inputs)
        }
        if let archer = advanceArcherSpacing(inputs) {
            return archer
        }
        if let defence = blockLoopPass(inputs) {
            return leaveCloseMoves(defence, wasMoving: closeMoves.move != nil)
        }
        let move = advanceCloseMoves(inputs)
        guard
            inputs.distance <= inputs.holdDistance(settings: settings), inputs.weaponOut,
            rollsAttack(inputs) else { return move }
        let wasMoving = closeMoves.move != nil
        return leaveCloseMoves(startAttackOrCast(inputs), wasMoving: wasMoving)
    }

    mutating func startCast(_ option: CombatSpellOption) -> CombatBehaviorStep {
        castCount += 1
        pendingCast = option
        enter(.casting)
        var step = unchanged()
        step.startedCast = option
        step.command = command(.hold)
        return step
    }

    /// Charging, and for a maintained spell holding it afterwards. The charge is the
    /// record's `chargeTime`; the hold time is ours. A target leaving range does not
    /// cancel the cast.
    private mutating func advanceCasting(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard let option = pendingCast else { return enterSpacing() }
        if option.purpose == .shout {
            return advanceShout(option, inputs: inputs)
        }
        let hold = max(0, option.chargeSeconds)
            + (option.isConcentration ? settings.concentrationSeconds : 0)
        guard phaseSeconds >= hold, inputs.castMayLeave else { return unchanged() }
        pendingCast = nil
        enter(.recovery)
        var step = unchanged()
        step.releasedCast = option
        return step
    }

    private mutating func advanceWindup() -> CombatBehaviorStep {
        guard isWindupOver else { return unchanged() }
        contactCount += 1
        secondsSinceShot = 0
        drawHold = 0
        enter(.contact)
        var step = unchanged()
        // The hit frames of a graph land its blows.
        step.reachedContact = graphSwing == nil
        return step
    }

    mutating func startAttack() -> CombatBehaviorStep {
        attackCount += 1
        enter(.windup)
        var step = unchanged()
        step.startedAttack = true
        step.attackHand = attackHand
        return step
    }

    // MARK: - Fleeing

    private mutating func enterFlee(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        enter(.fleeing)
        var step = unchanged()
        step.command = command(.flee(fleePoint(inputs)))
        return step
    }

    /// Running: ask for points further away until out of the fight, then hand back
    /// to the package. Recovering health does not bring the actor back.
    private mutating func advanceFleeing(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard inputs.distance < settings.fleeBreakDistance else { return endPursuit() }
        guard secondsSinceCommand >= settings.commandIntervalSeconds else { return unchanged() }
        var step = unchanged()
        step.command = command(.flee(fleePoint(inputs)))
        return step
    }

    /// A point to run to, turned by an angle drawn from the same generator the
    /// block roll uses so two actors fleeing one swing scatter.
    private mutating func fleePoint(_ inputs: CombatBehaviorInputs) -> SIMD3<Float> {
        // ±45 degrees.
        let turn = (Float(random.percent()) / 100 - 0.5) * (.pi / 2)
        return inputs.fleePoint(turnedBy: turn, settings: settings)
    }

    // MARK: - Searching and giving up

    /// Lost the target: go and look at the last place it was perceived.
    ///
    /// With no remembered position there is nothing to search — the level
    /// decayed to nothing before this step, which is 16.6's own rule that a
    /// stale investigate position can never be walked to — so the actor gives
    /// up outright rather than searching where it happens to be standing.
    private mutating func enterSearch(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard let position = inputs.awareness.lastKnownPosition else { return endPursuit() }
        searchCount += 1
        enter(.searching)
        var step = unchanged()
        step.startedSearch = true
        step.command = command(.investigate(position))
        return step
    }

    private mutating func advanceSearching(
        _ inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        if inputs.awareness.isDetected || inputs.isForced {
            enter(.approaching)
            return approach(inputs)
        }
        guard phaseSeconds >= settings.searchSeconds else { return unchanged() }
        return endPursuit()
    }

    /// The fight is over for this actor: stop moving and hand it back to its
    /// 16.5 package. Hostility is untouched — the actor still has its quarrel,
    /// and re-engages the moment it perceives the target again.
    private mutating func endPursuit() -> CombatBehaviorStep {
        enter(.disengaged)
        var step = unchanged()
        step.endedPursuit = true
        step.command = command(.hold)
        return step
    }
}

// MARK: - Bookkeeping

nonisolated extension CombatBehaviorMachine {
    func unchanged() -> CombatBehaviorStep {
        CombatBehaviorStep(phase: phase)
    }

    mutating func enter(_ next: CombatBehaviorPhase) {
        if next != phase {
            approachCasts = nil
        }
        if next != .recovery {
            chainsNextAttack = false
        }
        if ![.windup, .contact, .recovery].contains(next) {
            comboSwings = 0
        }
        if next != phase {
            closeMoves = CombatCloseMoveLoop(startedCount: closeMoves.startedCount)
            paths.entering(next)
            if [.fleeing, .searching, .idle, .disengaged].contains(next) {
                flankLoop.reset()
            }
        }
        if next == .windup {
            graphSwing = nil
        }
        keepBlockLoop(entering: next)
        phase = next
        phaseSeconds = 0
        nextAttackRoll = 0
    }

    /// A new combat target ends the move under way, and the loop starts again from its top
    /// (docs/skyrim/combat/movement.md#close-movement).
    mutating func changeTarget() {
        closeMoves = CombatCloseMoveLoop(startedCount: closeMoves.startedCount)
        paths.dropMove()
        flankLoop.reset()
    }

    /// Records that a command was issued this step and returns it, so the
    /// re-path interval is reset in exactly one place.
    mutating func command(_ issued: CombatMovementCommand) -> CombatMovementCommand {
        secondsSinceCommand = 0
        return issued
    }
}

nonisolated extension CombatBehaviorMachine {
    /// The one place a swing and a cast are chosen between
    /// (docs/skyrim/combat/behavior.md). Out of weapon reach, cast on the ranged roll;
    /// in reach, cast with probability `castChance`. Uses the seeded block-roll RNG.
    mutating func startAttackOrCast(
        _ inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        if let special = startSpecialCast(inputs) {
            return special
        }
        guard let option = inputs.castableSpell(settings: settings) else {
            return startGatedAttack(inputs)
        }
        guard inputs.distance <= inputs.strikingDistance(settings: settings)
        else { return startCast(option) }
        let roll = Float(random.percent()) / 100
        return roll < settings.castChance ? startCast(option) : startGatedAttack(inputs)
    }

    /// A melee attack starts only inside the range gate; outside it nothing starts.
    private mutating func startGatedAttack(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        inputs.passesAttackRangeGate() ? startAttack() : unchanged()
    }

    /// A style that prefers a weapon may close in rather than cast from range, unless
    /// the target is out of its weapon's absolute range. A chance of 1 draws nothing,
    /// so the seeded sequence stays as it was.
    private mutating func castsFromRange(_ inputs: CombatBehaviorInputs) -> Bool {
        guard settings.rangedCastChance < 1, inputs.unreachableDistance == nil
        else { return true }
        let absolute = inputs.strikingDistance(settings: settings) * settings
            .weaponAbsoluteRangeMult
        if inputs.distance > absolute {
            return true
        }
        if let approachCasts {
            return approachCasts
        }
        let casts = Float(random.percent()) / 100 < settings.rangedCastChance
        approachCasts = casts
        return casts
    }
}

/// Combos: a one-handed swing may chain into the next.
nonisolated extension CombatBehaviorMachine {
    /// A chained swing starts halfway through the follow-through, inside its window;
    /// otherwise the actor waits the gap. A target that stepped out of reach ends the chain.
    private mutating func advanceRecovery(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        if graphSwing != nil {
            return graphSwingGoesOn ? unchanged() : enterSpacing()
        }
        if chainsNextAttack, phaseSeconds >= settings.recoverySeconds / 2 {
            chainsNextAttack = false
            guard inputs.distance <= inputs.strikingDistance(settings: settings) else {
                comboSwings = 0
                return enterSpacing()
            }
            comboSwings += 1
            return startGatedAttack(inputs)
        }
        guard phaseSeconds >= settings.recoverySeconds else { return unchanged() }
        comboSwings = 0
        return enterSpacing()
    }

    private mutating func rollsChain(_ inputs: CombatBehaviorInputs) -> Bool {
        guard
            inputs.canChain, !blockLoop.isBashing,
            comboSwings + 1 < settings.maximumComboSwings else { return false }
        return Float(random.percent()) / 100 < settings.comboChance
    }
}

nonisolated extension CombatBehaviorMachine {
    /// What this actor is blocking with, or nil when its guard is down. The
    /// machine knows no equipment, so the coordinator swaps in `.shield` for a worn shield.
    public var blockKind: MeleeBlockKind? {
        phase == .blocking ? .weapon : nil
    }
}
