// What each procedure does after its walk gave up
// (docs/skyrim/ai/package-schedules.md#a-walk-whose-path-fails).

import OpenSkyWorldInterface

nonisolated extension PackageProcedureMachine {
    /// The length of the game's blocked wait, in game hours.
    static let blockedWaitHours = 0.02
    /// An escort asks for a walk at most once in this many seconds.
    static let escortWalkSeconds: Float = 1

    /// The state of a procedure that is neither a Sandbox nor an Acquire. A kind whose rule is
    /// not known fails.
    var stateAfterFailedWalk: PackageProcedureState {
        switch kind {
        case .travel, .sleep, .sit:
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
