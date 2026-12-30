// How a fighter scores the threats round it and picks the side of a dodge. Pure.
// See docs/skyrim/ai/danger-avoidance.md#dodging.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

/// One fighter among the threats of the moment.
nonisolated struct CombatDodgeRule {
    /// One of the two straight ways out of a threat's line of travel.
    struct Way: Equatable, Sendable {
        var end: SIMD3<Float>
        var length: Float
        /// Seen along the travel of the threat.
        var isLeft: Bool
        /// The run speed of the fighter to that side.
        var speed: Float

        var seconds: Float {
            length / speed
        }

        /// How far ahead the places of the other actors are expected.
        func bystanderSeconds(buffer: Float) -> Float {
            length > buffer ? min(length / (length - buffer), 10) : 10
        }
    }

    let threats: [DangerThreat]
    let body: DangerBody
    /// Current `Health`.
    let health: Float
    let settings: DangerSettings

    /// The threats that will hit the fighter on `track`, the most damage first.
    func listed(on track: DangerTrack) -> [DangerThreat] {
        threats.filter { $0.isNoticed(by: body) && $0.hits(body, on: track) }
            .sorted { ($1.damage, $0.id) < ($0.damage, $1.id) }
    }

    /// The damage of `hits` over the fighter's health.
    func score(of hits: [DangerThreat]) -> Float {
        guard health > 0 else { return 0 }
        return hits.reduce(0) { $0 + $1.damage } / health
    }

    func score(on track: DangerTrack) -> Float {
        score(of: threats.filter { $0.hits(body, on: track) })
    }

    var isSafeStanding: Bool {
        score(on: .standing(at: body.feet, seconds: settings.anticipateTime)) == 0
    }

    /// Whether part of the danger of `first` is still further away than the reaction time.
    func hasTime(first: Float, isMoving: Bool) -> Bool {
        let seconds = isMoving ? settings.movingReactionTime : settings.reactionTime
        return score(on: .standing(at: body.feet, seconds: seconds)) < first
    }

    /// The ways out of the line of `threat`, the preferred one first. `coin` picks the side of
    /// a fighter near the line. The body faces the threat, so the left of its line is the
    /// fighter's right.
    func ways(from threat: DangerThreat, speeds: CombatSideSpeeds, coin: Bool) -> [Way] {
        let travel = SIMD2(threat.velocity.x, threat.velocity.y)
        let speed = simd_length(travel)
        guard speed > 0 else { return [] }
        let line = travel / speed
        let left = SIMD2(-line.y, line.x)
        let toward = SIMD2(body.feet.x - threat.position.x, body.feet.y - threat.position.y)
        let along = simd_dot(toward, line)
        let across = simd_dot(toward, left)
        let offset = along > 0 ? simd_length(toward) * across / along : across
        let isLeft = abs(offset) < body.radius ? coin : offset > 0
        return [isLeft, !isLeft].compactMap { isLeft in
            let side: Float = isLeft ? 1 : -1
            let length = threat.startRadius - offset * side + 2 * body.radius
                + settings.bufferDistance
            let speed = isLeft ? speeds.right : speeds.left
            guard length > 0, speed > 0 else { return nil }
            let step = left * side * length
            return Way(
                end: body.feet + SIMD3(step.x, step.y, 0), length: length, isLeft: isLeft,
                speed: speed
            )
        }
    }

    /// The score along the move, and that of standing at its end when the move is short. Both
    /// parts start with the threats where they are now.
    func total(of way: Way) -> Float {
        let velocity = (way.end - body.feet) / way.seconds
        let moving = score(on: .moving(from: body.feet, velocity: velocity, seconds: way.seconds))
        guard way.seconds < settings.anticipateTime else { return moving }
        return moving + score(on: .standing(at: way.end, seconds: settings.anticipateTime))
    }

    /// The free way with the lowest total, or nil when none is good enough against `first`.
    func choice(of ways: [Way], first: Float, isFree: (Way) -> Bool) -> Way? {
        var best: (way: Way, total: Float)?
        for way in ways where isFree(way) {
            let total = total(of: way)
            guard total > 0 else { return way }
            guard total <= settings.acceptableScoreMult * first else { continue }
            if best.map({ total < $0.total }) ?? true {
                best = (way, total)
            }
        }
        return best?.way
    }
}

/// What one fighter does about the threats, between steps.
nonisolated struct CombatDodgeState {
    /// The walk that goes on after the fighter stood still for a threat.
    struct Stand {
        var until: Double
        var goal: SIMD3<Float>
        var pace: CombatPace
        var moves: CombatMoveLoop
    }

    enum Task {
        case watching
        case standing(Stand)
        case sidestep
    }

    var task = Task.watching
    /// The threats of the last list, and all that existed then.
    var listed: Set<DangerThreat.ThreatID> = []
    var known: Set<DangerThreat.ThreatID> = []
    var lookedAt = -Double.infinity

    /// Whether the list is made again now.
    func looks(at threats: [DangerThreat], now: Double) -> Bool {
        let age = now - lookedAt
        guard age < DangerSettings.lookSeconds else { return true }
        return age >= DangerSettings.newThreatLookSeconds
            && threats.contains { !known.contains($0.id) }
    }

    var isSidestepping: Bool {
        if case .sidestep = task { true } else { false }
    }
}

/// The threats of one step, read once for all fighters.
nonisolated struct CombatThreatList {
    let step: Double
    let threats: [DangerThreat]
}
