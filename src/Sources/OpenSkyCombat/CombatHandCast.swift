// The magic loop of one hand of an NPC fighter: when it casts, how long it holds a spell,
// and when it stops (docs/skyrim/combat/npc-casting.md#the-loop-of-one-hand).

import OpenSkyMagicInterface

/// What one pass of a hand's loop reads.
nonisolated struct CombatCastInputs {
    let item: CombatMagicItem
    /// What the caster runtime does in this hand now.
    var phase = SpellCastPhase.idle
    /// The graph lets the hand cast, the hands are drawn, and the actor does not stagger.
    var isReady = true
    /// The cast's own test: the kind, the cost, and the conditions.
    var passes = true
    /// A running concentration spell of this kind still has its reason.
    var goesOn: (Float) -> Bool = { _ in true }
    var isInRange = true
    var isInSight = true
    /// The group still notices the combat target, when the spell is aimed at it.
    var isNoticed = true
    /// The target stands within `CombatHandCast.nearDistance` of both bodies.
    var isNear = false
    /// The voice holds a spell, which stops a spell or a scroll in a hand.
    var isVoiceBusy = false
    /// The style's offensive multiplier.
    var offensive: Float = 0
    /// Nil when this hand's loop cannot dual cast.
    var dual: CombatDualInputs?
}

/// What a dual cast of the left hand's loop asks of the right hand.
nonisolated struct CombatDualInputs: Equatable {
    /// Both hands together can be paid.
    var canPay = true
    var otherPhase = SpellCastPhase.idle
    /// How long the right hand's concentration cast runs.
    var otherSeconds: Float = 0
}

/// What the loop asks the caster runtime to do.
nonisolated enum CombatCastOrder: Equatable {
    /// A refused dual cast becomes a single one in the same pass when `orSingle` is set.
    case begin(dual: Bool, orSingle: Bool)
    case release
    case stop
}

nonisolated struct CombatHandCast: Equatable {
    static let retrySeconds: Float = 0.25
    static let dualChance: Float = 0.33
    /// A concentration cast of the right hand that ran this long gives way to a dual cast.
    static let dualBreaksAfter: Float = 2.5
    static let otherHoldSeconds: Float = 0.01
    static let firstCheckSeconds: Float = 1
    static let startAngle: Float = 15 * .pi / 180
    static let stopAngle: Float = 22.5 * .pi / 180
    static let nearDistance: Float = 256

    enum Stage: Equatable {
        case waiting
        /// The dual cast is rolled and waits for the right hand.
        case awaitingRight(orSingle: Bool)
        case charging
        case held(seconds: Float)
        case releasing
        case running(seconds: Float, limit: Float, untilCheck: Float)
    }

    private(set) var stage = Stage.waiting
    private(set) var wait: Float = 0

    var isCasting: Bool {
        switch stage {
        case .waiting, .awaitingRight: false
        case .charging, .held, .releasing, .running: true
        }
    }

    /// False while only the caster's phase moves the loop on.
    var needsReads: Bool {
        if case .releasing = stage { false } else { true }
    }

    /// How long a concentration cast runs; 0 without one.
    var runningSeconds: Float {
        if case let .running(seconds, _, _) = stage { seconds } else { 0 }
    }

    /// The chance a pass casts at all.
    static func chance(of item: CombatMagicItem, offensive: Float) -> Float {
        guard item.use.kind == .attack else { return 1 }
        return item.isConcentration
            ? blend(offensive, 0.25, 1) : blend(offensive, 0.05, 0.75)
    }

    /// `a` at 0 and `b` at 1 on a straight line.
    static func blend(_ share: Float, _ a: Float, _ b: Float) -> Float {
        let share = share.isFinite ? min(max(share, 0), 1) : 0
        return a + (b - a) * share
    }

    /// One step. `aims` tells whether the aim is within an angle to each side with a clear
    /// path, and `roll` gives 0 to 1.
    mutating func step(
        by seconds: Float, _ inputs: CombatCastInputs, aims: (Float) -> Bool, roll: () -> Float
    ) -> CombatCastOrder? {
        switch stage {
        case .waiting:
            return pass(by: seconds, inputs, aims: aims, roll: roll)
        case let .awaitingRight(orSingle):
            return startDual(inputs, orSingle: orSingle)
        case .charging:
            charge(inputs, roll: roll)
            return nil
        case let .held(left):
            return hold(left - seconds, inputs, aims: aims)
        case .releasing:
            if inputs.phase == .idle {
                rest(0)
            }
            return nil
        case let .running(elapsed, limit, untilCheck):
            stage = .running(
                seconds: elapsed + seconds, limit: limit, untilCheck: untilCheck - seconds
            )
            return run(inputs, aims: aims, roll: roll)
        }
    }

    /// The caster took the start.
    mutating func began() {
        stage = .charging
    }

    /// The caster refused the start.
    mutating func refused() {
        rest(Self.retrySeconds)
    }

    /// Something outside the loop broke the cast off.
    mutating func reset() {
        rest(0)
    }

    private mutating func rest(_ seconds: Float) {
        stage = .waiting
        wait = seconds
    }

    // MARK: - Starting

    private mutating func pass(
        by seconds: Float, _ inputs: CombatCastInputs, aims: (Float) -> Bool, roll: () -> Float
    ) -> CombatCastOrder? {
        wait -= seconds
        guard wait <= 0, inputs.phase == .idle else { return nil }
        wait = Self.retrySeconds
        let chance = Self.chance(of: inputs.item, offensive: inputs.offensive)
        let dual = inputs.dual != nil && roll() < Self.dualChance * chance
        let single = roll() < chance
        guard dual || single, mayStart(inputs, aims: aims) else { return nil }
        if dual, inputs.dual?.canPay == true {
            stage = .awaitingRight(orSingle: single)
            return startDual(inputs, orSingle: single)
        }
        return single ? .begin(dual: false, orSingle: false) : nil
    }

    private func mayStart(_ inputs: CombatCastInputs, aims: (Float) -> Bool) -> Bool {
        guard inputs.isReady, inputs.passes, inputs.isInRange else { return false }
        if inputs.isVoiceBusy, !inputs.item.isStaff {
            return false
        }
        guard inputs.item.isConcentration else { return true }
        return inputs.isInSight && (!inputs.item.needsAim || aims(Self.startAngle))
    }

    private mutating func startDual(
        _ inputs: CombatCastInputs, orSingle: Bool
    ) -> CombatCastOrder? {
        guard let dual = inputs.dual else {
            rest(0)
            return nil
        }
        let gives = dual.otherPhase == .concentrating && dual.otherSeconds > Self.dualBreaksAfter
        return dual.otherPhase == .idle || gives ? .begin(dual: true, orSingle: orSingle) : nil
    }

    // MARK: - Running

    private mutating func charge(_ inputs: CombatCastInputs, roll: () -> Float) {
        switch inputs.phase {
        case .idle:
            rest(0)
        case .charging:
            return
        case .ready:
            guard !inputs.item.isConcentration else { return }
            stage = .held(seconds: Self.holdSeconds(inputs, roll: roll))
        case .concentrating:
            let limit = inputs.item.use.kind == .attack
                ? 4 + (Self.blend(inputs.offensive, 4, 10) - 4) * roll() : .infinity
            stage = .running(seconds: 0, limit: limit, untilCheck: Self.firstCheckSeconds)
        }
    }

    /// How long a charged spell stays in the hand before the first try to release it.
    static func holdSeconds(_ inputs: CombatCastInputs, roll: () -> Float) -> Float {
        guard inputs.item.use.kind == .attack else { return otherHoldSeconds }
        let longest = blend(inputs.isNear ? 1 : inputs.offensive, 1.5, 0.5)
        return 0.1 + (longest - 0.1) * roll()
    }

    private mutating func hold(
        _ left: Float, _ inputs: CombatCastInputs, aims: (Float) -> Bool
    ) -> CombatCastOrder? {
        guard inputs.phase != .idle else {
            rest(Self.retrySeconds)
            return nil
        }
        stage = .held(seconds: left)
        guard left <= 0 else { return nil }
        let isSelf = inputs.item.targetsSelf
        guard
            isSelf || inputs.isInSight && inputs.isNoticed,
            !inputs.item.needsAim || aims(Self.startAngle)
        else {
            stage = .held(seconds: Self.retrySeconds)
            return nil
        }
        stage = .releasing
        return .release
    }

    private mutating func run(
        _ inputs: CombatCastInputs, aims: (Float) -> Bool, roll: () -> Float
    ) -> CombatCastOrder? {
        guard case let .running(elapsed, limit, untilCheck) = stage else { return nil }
        let wait = Self.waitAfter(inputs, roll: roll)
        guard inputs.phase == .concentrating else {
            rest(wait)
            return nil
        }
        guard untilCheck <= 0 else { return nil }
        stage = .running(seconds: elapsed, limit: limit, untilCheck: Self.retrySeconds)
        let isAttack = inputs.item.use.kind == .attack
        let isAimed = !isAttack || !inputs.item.needsAim
            || inputs.isInRange && aims(Self.stopAngle)
        guard elapsed >= limit || !inputs.goesOn(elapsed) || !isAimed else { return nil }
        rest(wait)
        return .stop
    }

    /// Only a concentration attack spell has a wait of its own.
    static func waitAfter(_ inputs: CombatCastInputs, roll: () -> Float) -> Float {
        guard inputs.item.isConcentration, inputs.item.use.kind == .attack else { return 0 }
        let longest = blend(inputs.offensive, 2.5, 0.5)
        return max(0.5, 0.5 + (longest - 0.5) * roll() - inputs.item.chargeSeconds)
    }
}
