// The movement loop of a fighter. It runs beside the attack, block, and cast loops: it picks
// a branch, tries that branch's moves in order, and runs the first that starts until it
// ends. See docs/skyrim/combat/movement.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import simd

nonisolated struct CombatMoveLoop: Equatable, Sendable {
    typealias Kind = CombatMoveOrder.Kind

    enum Branch: String, Equatable, Sendable {
        case close, flanking, ranged
    }

    struct Move: Equatable, Sendable {
        var kind: Kind
        var startedAt: Float
        /// The next test of the move's own rule.
        var nextCheck: Float
        /// The world took the walk. A move without one stands.
        var isWalking = false
        /// The pace that follows the distance, and when it is worked out again.
        var pace: CombatPace?
        var nextPace: Float = 0
        /// When the walk is asked for again after its path failed.
        var nextAsk: Float = .infinity
        /// Where the target was heading at the last search, for a walk that follows it.
        var followed: SIMD3<Float>?
        var nextFollow: Float = 0
        /// When the path of an advance first failed.
        var failedSince: Float?
    }

    /// What one step reads beside the inputs.
    struct Rules: Sendable {
        var settings: CombatBehaviorSettings
        /// The advance radii without any reach.
        var radii: CombatAdvanceRadii
        var approachPace: CombatPace
        /// An attack is in progress, which keeps a stalk past its time.
        var isAttacking = false
    }

    enum Start {
        case order(CombatMoveOrder)
        /// The choice is done without a walk.
        case done(CombatMoveStep)
        case failed
    }

    /// The branch is chosen again this often, also in the middle of a move.
    static let branchSeconds: Float = 0.25
    static let waitSeconds: Float = 0.25
    static let checkSeconds: Float = 0.1
    static let firstCheckSeconds: Float = 0.5
    /// A failed path of the advance is asked for again after this, and the advance fails once
    /// its path has failed for longer than `advanceFailSeconds`.
    static let retrySeconds: Float = 0.25
    static let advanceFailSeconds: Float = 1
    /// Slower than this, in units a second, a target lets an advance end early.
    static let stillTargetSpeed: Float = 5

    private(set) var clock: Float = 0
    private(set) var branch: Branch?
    private var nextBranch: Float = 0
    var move: Move?
    /// The choices left in this pass. Nil between passes.
    var pending: [Kind]?
    var nextPass: Float = 0
    /// The flanking loop did its stalk, so its choices come next.
    var hasStalked = false
    /// No attack location is looked for before this.
    var nextLocation: Float = 0
    /// Moves started since construction, for the readout.
    private(set) var startedCount = 0

    /// One step of the loop.
    mutating func advance(
        by seconds: Float, inputs: CombatBehaviorInputs, rules: Rules,
        random: inout ConditionRandom
    ) -> CombatMoveStep {
        clock += seconds
        var step = CombatMoveStep()
        if clock >= nextBranch {
            nextBranch = clock + Self.branchSeconds
            let next = Self.branch(inputs, settings: rules.settings)
            if next != branch {
                step.stops = dropMove()
                step.freesPlace = next == .ranged && branch != nil
                branch = next
                hasStalked = false
            }
        }
        if let running = move {
            return check(running, inputs: inputs, rules: rules, step: step)
        }
        guard clock >= nextPass else { return step }
        var choices = pending ?? pass(inputs, rules: rules, random: &random)
        while !choices.isEmpty {
            let kind = choices.removeFirst()
            switch start(kind, inputs: inputs, rules: rules, random: &random) {
            case .failed:
                continue
            case let .done(done):
                pending = nil
                step.booksHere = done.booksHere
                return step
            case let .order(order):
                pending = choices
                begin(order, inputs: inputs)
                step.order = order
                step.stops = false
                return step
            }
        }
        endPass(wait: Self.waitSeconds)
        return step
    }

    static func branch(
        _ inputs: CombatBehaviorInputs, settings: CombatBehaviorSettings
    ) -> Branch {
        if inputs.distances.isRanged {
            return .ranged
        }
        return settings.flank == nil ? .close : .flanking
    }

    /// Ends the move under way and its pass. True when the fighter was walking.
    @discardableResult
    mutating func dropMove() -> Bool {
        let wasWalking = move?.isWalking == true
        move = nil
        pending = nil
        return wasWalking
    }

    /// Ends the whole loop, for a fighter that flees, searches, or stops fighting.
    mutating func reset() {
        self = CombatMoveLoop(startedCount: startedCount)
    }

    init(startedCount: Int = 0) {
        self.startedCount = startedCount
    }

    mutating func endPass(wait seconds: Float) {
        pending = nil
        nextPass = clock + seconds
    }

    private mutating func begin(_ order: CombatMoveOrder, inputs: CombatBehaviorInputs) {
        startedCount += 1
        var next = Move(
            kind: order.kind, startedAt: clock,
            nextCheck: clock + Self.firstCheck(of: order.kind)
        )
        next.isWalking = order.way != .stand
        next.pace = order.pacesByDistance ? order.pace : nil
        next.followed = CombatPathFollow.follows(order) ? inputs.targetAhead : nil
        move = next
    }

    private static func firstCheck(of kind: Kind) -> Float {
        [.fallBack, .fallBackToRanged, .toRange].contains(kind) ? firstCheckSeconds : checkSeconds
    }

    /// The world took or refused the walk of the last order. A refused advance asks again; any
    /// other move fails, and the next step tries what is left of the pass.
    mutating func note(accepted: Bool, retries: Bool) {
        guard var running = move else { return }
        if accepted {
            running.isWalking = true
            running.failedSince = nil
            move = running
            return
        }
        guard running.kind == .advance || running.kind == .reposition else {
            move = nil
            if running.kind == .goToAlly {
                // It is the last search for a place to attack from, so all of them failed.
                nextLocation = clock + CombatAttackLocation.failedSeconds
            }
            return
        }
        running.isWalking = false
        running.failedSince = running.failedSince ?? clock
        running.nextAsk = retries ? clock + Self.retrySeconds : .infinity
        move = running
    }

    static func roll(_ chance: Float, _ random: inout ConditionRandom) -> Bool {
        unit(&random) < chance
    }

    /// Finer than a percent roll, because some chances are a few percent.
    static func unit(_ random: inout ConditionRandom) -> Float {
        Float(random.next() % 10000) / 10000
    }
}

// MARK: - The choices

nonisolated extension CombatMoveLoop {
    private mutating func pass(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> [Kind] {
        switch branch ?? .close {
        case .close:
            return closePass(inputs, rules: rules, random: &random)
        case .flanking:
            let near = inputs.distances.greatest + (rules.settings.flank?.stalkBand ?? 0)
            if !hasStalked, inputs.distance3D < near {
                hasStalked = true
                return [.stalk]
            }
            hasStalked = false
            return [.flank, .chase, .flankDistant, .watch]
        case .ranged:
            return rangedPass(inputs, rules: rules, random: &random)
        }
    }

    private mutating func start(
        _ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        switch kind {
        case .advance, .reposition, .surround, .distantCircle, .fallBackToRanged:
            startOutOfPlace(kind, inputs: inputs, rules: rules, random: &random)
        case .circle, .fallBack, .backOff:
            startInRange(kind, inputs: inputs, rules: rules, random: &random)
        case .stalk, .flank, .chase, .flankDistant, .watch:
            startFlanking(kind, inputs: inputs, rules: rules)
        case .toRange, .strafe, .stepAside, .searchPath, .goToAlly, .toCover, .leaveCover:
            startRanged(kind, inputs: inputs, rules: rules, random: &random)
        }
    }
}

// MARK: - Running a move

nonisolated extension CombatMoveLoop {
    enum Outcome: Equatable {
        case running, ended
        /// Ended, and the loop waits this long.
        case waits(Float)
        /// The fighter took a place where it stands.
        case booked
        /// The advance found no path for too long.
        case failedAdvance
    }

    private mutating func check(
        _ running: Move, inputs: CombatBehaviorInputs, rules: Rules, step: CombatMoveStep
    ) -> CombatMoveStep {
        var step = step
        switch outcome(of: running, inputs: inputs, rules: rules) {
        case .running:
            goOn(inputs: inputs, rules: rules, step: &step)
        case .ended:
            step.stops = dropMove() && inputs.pathPoint != nil
        case let .waits(seconds):
            step.stops = dropMove() && inputs.pathPoint != nil
            nextPass = clock + seconds
        case .booked:
            step.stops = dropMove() && inputs.pathPoint != nil
            step.booksHere = true
        case .failedAdvance:
            // The rest of the pass follows: surround, then distant circle.
            move = nil
            step.failedAdvance = inputs.distances.reach - inputs.distances.radii
                + rules.radii.inner
        }
        return step
    }

    private func outcome(
        of running: Move, inputs: CombatBehaviorInputs, rules: Rules
    ) -> Outcome {
        switch running.kind {
        case .advance, .reposition, .chase, .flank, .stalk, .watch, .flankDistant:
            approachOutcome(of: running, inputs: inputs, rules: rules)
        default:
            stepOutcome(of: running, inputs: inputs, rules: rules)
        }
    }

    /// A move that goes on: its walk is asked again, or gets a new pace.
    private mutating func goOn(
        inputs: CombatBehaviorInputs, rules: Rules, step: inout CombatMoveStep
    ) {
        guard var running = move else { return }
        defer { move = running }
        if clock >= running.nextCheck {
            running.nextCheck = clock + Self.checkSeconds
        }
        if running.kind == .stalk {
            stepStalk(&running, inputs: inputs, rules: rules, step: &step)
            return
        }
        let isDue = clock >= running.nextAsk || CombatPathFollow.isDue(&running, clock, inputs)
        if isDue, let order = asked(running.kind, inputs: inputs, rules: rules) {
            running.nextAsk = .infinity
            running.followed = inputs.targetAhead
            running.pace = order.pace
            step.order = order
            step.order?.asksAgain = true
            return
        }
        guard let pace = running.pace, running.isWalking, clock >= running.nextPace else { return }
        let advance = rules.settings.advance ?? CombatAdvanceSettings()
        running.nextPace = clock + (
            pace.brakesHard ? advance.slowdownUpdateSeconds : advance.updateSeconds
        )
        guard rules.approachPace != pace else { return }
        running.pace = rules.approachPace
        step.pace = Self.pace(of: running.kind, rules: rules)
    }
}
