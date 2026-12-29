// The combat machine's choices that read the game's settings: the walk inside the advance
// radius, the caster's back-off, a heal below the restore threshold, an aimed shout, and
// a flying actor's air and perch stages (docs/skyrim/combat/behavior.md#game-settings).

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import simd

nonisolated extension CombatBehaviorPhase {
    /// Closing in or waiting for the next attack: nothing is in flight.
    var isWaitingToAttack: Bool {
        self == .approaching || self == .spacing || self == .blocking
    }
}

nonisolated extension CombatBehaviorMachine {
    /// The actor's graph started the stagger, so it lasts until the graph ends it, at
    /// most `limit` seconds.
    mutating func graphStartedStagger(limit: Float) {
        guard phase == .staggered else { return }
        staggerHold = limit
    }

    /// The graph ended the stagger: the next step leaves the phase.
    mutating func graphEndedStagger() {
        guard phase == .staggered, staggerHold != nil else { return }
        staggerHold = 0
    }

    mutating func graphStartedSwing() {
        guard phase == .windup else { return }
        graphSwing = .running
    }

    /// The graph refused the attack before it started, so the swing has none yet.
    mutating func graphRefusedSwing() {
        graphSwing = nil
    }

    /// The graph reached a hit frame.
    mutating func graphStruck() {
        guard graphSwing == .running else { return }
        graphSwing = .struck
    }

    /// The graph ended the swing or opened its combo window: the next attack may start.
    mutating func graphEndedSwing() {
        guard graphSwing != nil else { return }
        graphSwing = .ended
    }

    var isWindupOver: Bool {
        graphSwing.map { $0 != .running || phaseSeconds >= CombatGraphSwing.longestSeconds }
            ?? (phaseSeconds >= settings.windupSeconds)
    }

    var graphSwingGoesOn: Bool {
        graphSwing != .ended && phaseSeconds < CombatGraphSwing.longestSeconds
    }

    mutating func advanceStaggered() -> CombatBehaviorStep {
        guard phaseSeconds >= staggerHold ?? settings.staggerSeconds else { return unchanged() }
        // Straight to spacing rather than to a fresh gap: the distance check at
        // the top of `advanceSpacing` sends it back to approaching if the target
        // used the stagger to walk away.
        enter(.spacing)
        return unchanged()
    }

    /// A step that closes on the target, at the pace of its distance band.
    mutating func approach(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        var step = unchanged()
        step.command = command(.approach(inputs.targetPosition))
        step.pace = approachPace(inputs)
        return step
    }

    /// A heal when hurt below the threshold, else a shout when one is ready and reaches.
    mutating func startSpecialCast(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep? {
        specialCast(inputs).map { startCast($0) }
    }

    func specialCast(_ inputs: CombatBehaviorInputs) -> CombatSpellOption? {
        inputs.healSpell(settings: settings)
            ?? (shoutCooldown <= 0 ? inputs.shout(settings: settings) : nil)
    }

    /// A caster too close to its target steps back to the back-off radius first, for at
    /// most `backOffSeconds` of the approach. Nil when it may cast now.
    mutating func backOff(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep? {
        let radius = advanceRadii(inputs).inner
        guard inputs.distance < radius, phaseSeconds < settings.backOffSeconds
        else { return nil }
        guard secondsSinceCommand >= settings.commandIntervalSeconds else { return unchanged() }
        var step = unchanged()
        step.command = command(.flee(inputs.retreatPoint(to: radius)))
        return step
    }

    /// The attack spell that is charged once `seconds` more have passed, and then waits for a
    /// free line of fire. Nil for a concentration spell, which starts before its test.
    func chargedAttack(after seconds: Float) -> CombatSpellOption? {
        guard
            phase == .casting, let option = pendingCast, option.purpose == .attack,
            !option.isConcentration, phaseSeconds + seconds >= option.chargeSeconds
        else { return nil }
        return option
    }

    /// A shout aims for at least the aim time and lets go once the actor faces the target.
    /// Facing away for twice the aim time drops it, and the actor waits the retry time.
    mutating func advanceShout(
        _ option: CombatSpellOption, inputs: CombatBehaviorInputs
    ) -> CombatBehaviorStep {
        guard phaseSeconds >= settings.shoutAimSeconds else { return unchanged() }
        let aimed = inputs.facingError.isFinite
            && abs(inputs.facingError) <= settings.shoutToleranceRadians
        guard aimed else {
            guard phaseSeconds >= settings.shoutAimSeconds * 2 else { return unchanged() }
            shoutCooldown = max(0, settings.shoutRetrySeconds)
            return enterSpacing()
        }
        pendingCast = nil
        shoutCooldown = max(0, option.cooldownSeconds)
        enter(.recovery)
        var step = unchanged()
        step.releasedCast = option
        return step
    }

    /// Moves a flying actor's stage clock while it fights.
    mutating func advanceFlight(seconds: Float, inputs: CombatBehaviorInputs) {
        guard inputs.flies, phase.isEngaged else { return }
        var generator = random
        _ = flight.advance(seconds: seconds, settings: settings.flight) {
            Float(generator.percent()) / 100
        }
        random = generator
    }

    /// In the air a flying actor circles at the orbit distance; on a perch it holds. Either
    /// way it heals, shouts, and casts from range, but does not swing.
    mutating func advanceAirborne(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        if phase == .blocking {
            enter(.spacing)
        }
        let ready = phase != .spacing || phaseSeconds >= settings.attackIntervalSeconds
        if ready, let special = startSpecialCast(inputs) {
            return special
        }
        if ready, let option = inputs.castableSpell(settings: settings) {
            return startCast(option)
        }
        guard secondsSinceCommand >= settings.commandIntervalSeconds else { return unchanged() }
        var step = unchanged()
        if flight.stage == .perch {
            step.command = command(.hold)
        } else {
            let point = inputs.orbitPoint(radius: settings.flight.orbitDistance, step: .pi / 6)
            step.command = command(.approach(point))
        }
        return step
    }
}

/// How far the graph is in a swing it plays.
nonisolated enum CombatGraphSwing: Equatable, Sendable {
    case running
    case struck
    case ended

    /// How long a graph that never fires its marks may hold the actor's attacks.
    /// OpenSky's own.
    static let longestSeconds = ScriptedAttack.longestSeconds
}
