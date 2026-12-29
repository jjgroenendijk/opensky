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
    var attackCount = 0
    private(set) var contactCount = 0
    var blockCount = 0
    private(set) var searchCount = 0

    /// Seeded per actor, drawn from only for the block roll.
    var random: ConditionRandom
    /// Seconds since the last movement command, so a chase re-paths on the
    /// stated interval rather than every step.
    var secondsSinceCommand: Float = 0
    /// The air, perch, and ground stages of a flying actor's fight.
    public internal(set) var flight = CombatFlightCycle()
    /// True through a recovery whose next swing follows at once: `GetAttackState` 4.
    private(set) var chainsNextAttack = false
    /// Swings so far in the current chain.
    private(set) var comboSwings = 0
    /// Seconds since this archer last loosed a shot, for its shot chance.
    var secondsSinceShot: Float = .infinity
    /// When each hand of a ready fighter rolls its attack chance again.
    var handRolls = CombatHandRolls()
    /// Seconds since its last attack ended, for the wait on a clip that still moves it.
    var secondsSinceAttackEnd: Float = .infinity
    /// The movement loop of a styled fighter.
    var moves = CombatMoveLoop()
    /// The block, block attack, and bash rolls of a styled actor.
    var blockLoop = CombatBlockLoop()
    /// Seconds since the fighter last lost health, which its advance radii read.
    var secondsSinceDamaged: Float = .infinity
    var lastHealthFraction: Float?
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
    mutating func step(seconds: Float, inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard seconds > 0, seconds.isFinite else { return unchanged() }
        phaseSeconds += seconds
        secondsSinceCommand += seconds
        secondsSinceShot += seconds
        blockLoop.tick(seconds)
        handRolls.tick(seconds)
        secondsSinceAttackEnd += seconds
        advanceFlight(seconds: seconds, inputs: inputs)
        noteHealth(inputs.healthFraction, seconds: seconds)
        var step = advance(inputs)
        if settings.movesByStyle {
            step = moving(step, inputs: inputs, seconds: seconds)
        }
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
        case .standingBy:
            // The package let go of it, so its combat behaviour is built again.
            enter(.approaching)
            return advanceFighting(inputs)
        default: return advanceFighting(inputs)
        }
    }

    /// One fixed step of a fighter whose package ignores combat. It orders nothing
    /// (docs/skyrim/combat/groups.md#ignore-combat).
    /// - Returns: true in the step that stops its own combat behaviour.
    mutating func standBy(seconds: Float, isSearching: Bool) -> Bool {
        guard seconds > 0, seconds.isFinite else { return false }
        phaseSeconds += seconds
        let wasFighting = phase.isEngaged && phase != .standingBy && phase != .searching
        if !phase.isEngaged {
            fightCount += 1
        }
        let next = isSearching ? CombatBehaviorPhase.searching : .standingBy
        if phase != next {
            enter(next)
        }
        return wasFighting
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
        enter(.staggered)
        return true
    }

    /// Ends the fight outright without touching the counts, for `StopCombat`
    /// and for an actor whose cell unloaded.
    public mutating func park() {
        enter(.idle)
        secondsSinceCommand = 0
        flight.reset()
    }

    // MARK: - Waiting

    /// A member of a combat group that does not fight yet starts at once. A frightened actor
    /// "will not flee until combat begins", and then runs at once. Any other actor whose
    /// Confidence breaks it off starts the fight first and flees on the next step.
    private mutating func advanceWaiting(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard inputs.mayStartCombat else { return unchanged() }
        fightCount += 1
        flight.reset()
        if inputs.influence.flees {
            return enterFlee()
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
        if inputs.shouldFlee {
            return enterFlee()
        }
        if inputs.isSearching {
            return enterSearch()
        }
        if inputs.flies, flight.stage != .ground, phase.isWaitingToAttack {
            return advanceAirborne(inputs)
        }
        if settings.movesByStyle, phase.isWaitingToAttack {
            return advanceReady(inputs)
        }
        switch phase {
        case .approaching: return advanceApproaching(inputs)
        case .spacing: return advanceSpacing(inputs)
        case .blocking: return advanceBlocking(inputs)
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

    private mutating func advanceApproaching(
        _ inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        guard inputs.distance > inputs.strikingDistance(settings: settings)
        else { return enterSpacing() }
        guard secondsSinceCommand >= settings.commandIntervalSeconds else { return unchanged() }
        return approach(inputs)
    }

    private mutating func advanceSpacing(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard inputs.distance <= inputs.holdDistance(settings: settings) else {
            enter(.approaching)
            return approach(inputs)
        }
        guard phaseSeconds >= settings.attackIntervalSeconds, inputs.weaponOut
        else { return unchanged() }
        if let range = inputs.archery {
            return shot(inputs, range: range) ?? enterSpacing()
        }
        return startGatedAttack(inputs)
    }

    private mutating func advanceWindup() -> CombatBehaviorStep {
        guard isWindupOver else { return unchanged() }
        contactCount += 1
        secondsSinceShot = 0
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

    /// The fight's escape steps move the actor from here.
    private mutating func enterFlee() -> CombatBehaviorStep {
        enter(.fleeing)
        return unchanged()
    }

    private mutating func advanceFleeing(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        guard inputs.shouldFlee else {
            enter(.approaching)
            return approach(inputs)
        }
        return unchanged()
    }

    // MARK: - Searching

    /// The group lost every target. The group's search moves the actor from here.
    private mutating func enterSearch() -> CombatBehaviorStep {
        searchCount += 1
        enter(.searching)
        var step = unchanged()
        step.startedSearch = true
        return step
    }

    private mutating func advanceSearching(
        _ inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        guard !inputs.isSearching else { return unchanged() }
        enter(.approaching)
        return approach(inputs)
    }

    /// The target died: stop moving. The group ends the fight, or gives another target.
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
        if next != .recovery {
            chainsNextAttack = false
        }
        if ![.windup, .contact, .recovery].contains(next) {
            comboSwings = 0
        }
        if phase.isMeleeAttack, !next.isMeleeAttack {
            secondsSinceAttackEnd = 0
        }
        if next.isWaitingToAttack, !phase.isWaitingToAttack {
            handRolls = CombatHandRolls()
        }
        if next == .windup {
            graphSwing = nil
        }
        keepBlockLoop(entering: next)
        phase = next
        phaseSeconds = 0
    }

    /// Drops a guard, a held shot, or a spell, and stays in the fight.
    mutating func endAction() {
        guard phase.isEngaged else { return }
        enter(.approaching)
        secondsSinceCommand = 0
    }

    /// A new combat target ends the move under way, and the loop starts again from its top
    /// (docs/skyrim/combat/movement.md#close-movement).
    mutating func changeTarget() {
        moves.reset()
    }

    /// Records that a command was issued this step and returns it, so the
    /// re-path interval is reset in exactly one place.
    mutating func command(_ issued: CombatMovementCommand) -> CombatMovementCommand {
        secondsSinceCommand = 0
        return issued
    }
}

nonisolated extension CombatBehaviorMachine {
    /// A melee attack starts only inside the range gate; outside it nothing starts.
    mutating func startGatedAttack(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        inputs.passesAttackRangeGate() ? startAttack() : unchanged()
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
