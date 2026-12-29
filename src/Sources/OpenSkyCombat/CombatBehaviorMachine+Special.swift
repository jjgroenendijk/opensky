// The combat machine's choices that read the game's settings: the walk inside the advance
// radius, and a flying actor's air and perch stages (docs/skyrim/combat/behavior.md#game-settings).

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

    /// Moves a flying actor's stage clock while it fights.
    mutating func advanceFlight(seconds: Float, inputs: CombatBehaviorInputs) {
        guard inputs.flies, phase.isEngaged else { return }
        var generator = random
        _ = flight.advance(seconds: seconds, settings: settings.flight) {
            Float(generator.percent()) / 100
        }
        random = generator
    }

    /// In the air a flying actor circles at the orbit distance; on a perch it holds. It
    /// swings in neither.
    mutating func advanceAirborne(_ inputs: CombatBehaviorInputs) -> CombatBehaviorStep {
        if phase == .blocking {
            enter(.spacing)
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
