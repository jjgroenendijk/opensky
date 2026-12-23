// What each procedure does after its walk gave up
// (docs/skyrim/ai/package-schedules.md#a-walk-whose-path-fails).

import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// The length of the game's blocked wait, in game hours.
    static let blockedWaitHours = 0.02
    /// An escort asks for a walk at most once in this many seconds.
    static let escortWalkSeconds: Float = 1

    /// The state of a procedure that is neither a Sandbox nor an Acquire. A kind without a rule
    /// of its own fails, so its step runs again in the next update.
    var stateAfterFailedWalk: PackageProcedureState {
        switch kind {
        case .travel, .sleep, .sit, .wander:
            .blocked(untilHours: nil)
        case .escort:
            .waiting
        case .flee where setup.flag:
            .waiting
        case .flee, .forceGreet, .activate:
            lastGoal.map { .rewalking($0) } ?? .waiting
        case .patrol:
            setup.staticPathing ? .waiting : .rewalking(patrolGoal)
        default:
            .failed
        }
    }

    var isBlocked: Bool {
        if case .blocked = state {
            return true
        }
        return false
    }

    /// A Wander inside its area picks a new point when its idle time runs out. Outside it asks
    /// for the same walk again.
    mutating func wanderAfterFailedWalk(feet: SIMD3<Float>?) -> [PackageProcedureCommand] {
        let isInside = feet.map {
            !place.isElsewhere && simd_length(SIMD2($0.x - center.x, $0.y - center.y)) <= radius
        } ?? true
        guard !isInside, let lastGoal else {
            state = .idleStop(secondsRemaining: Self.wanderIdleSeconds)
            return []
        }
        return move(to: lastGoal)
    }

    /// Ends the blocked wait. The walk goes to where the target is now.
    mutating func walkAfterBlockedWait(at hours: Double) -> [PackageProcedureCommand] {
        guard case let .blocked(end) = state else { return [] }
        guard let end else {
            state = .blocked(untilHours: hours + Self.blockedWaitHours)
            return []
        }
        return hours >= end ? move(to: goal) : []
    }
}
