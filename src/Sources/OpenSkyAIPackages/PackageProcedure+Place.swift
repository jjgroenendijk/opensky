// The place of a running procedure follows its reference: a Travel walks again, and a
// sandbox measures from the new centre at once (docs/skyrim/ai/package-schedules.md).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// The place a procedure works at, once it left the one in its setup.
nonisolated struct PackagePlaceProgress: Equatable, Sendable {
    var center: SIMD3<Float>?
    var reference: PackagePlaceReference?
    /// Where the sandbox's centre goes next, and the seconds until then.
    var next: PackagePlaceStep?
    var secondsLeft: Float = 0
    /// The centre changed along its chain, and the actor was not checked against it yet.
    var isNew = false
}

nonisolated extension PackageProcedureMachine {
    /// How far the reference may be from the goal before a Travel asks for a new path.
    private static let goalSlack: Float = 300
    private static let actorGoalSlack: Float = 100

    var placeReference: PackagePlaceReference? {
        place.reference ?? setup.placeReference
    }

    /// Whether the machine must hear that its reference stands at `point`.
    func needsPlace(_ point: SIMD3<Float>) -> Bool {
        !isFinished && (place.isNew || point != center)
    }

    /// The reference stands at `point` now, and the actor at `actor`.
    mutating func handlePlace(
        _ point: SIMD3<Float>, actor: SIMD3<Float>
    ) -> [PackageProcedureCommand] {
        place.center = point
        place.isNew = false
        switch kind {
        case .travel:
            guard state == .moving, let goal = lastGoal else { return [] }
            let slack = placeReference?.kind == .actor ? Self.actorGoalSlack : Self.goalSlack
            return simd_distance(goal, point) > slack ? move(to: point) : []
        case .sandbox:
            return walkBackIntoSandbox(from: actor)
        default:
            return []
        }
    }

    private mutating func walkBackIntoSandbox(
        from actor: SIMD3<Float>
    ) -> [PackageProcedureCommand] {
        guard !isInSandboxArea(actor, radius: searchRadius) else { return [] }
        switch state {
        case let .sandboxing(activity):
            return endSandboxActivity(activity) + move(to: nextWanderPoint())
        case .moving:
            guard let goal = lastGoal, !isInSandboxArea(goal, radius: searchRadius)
            else { return [] }
            return leaveSandboxPlace() + move(to: nextWanderPoint())
        default:
            return []
        }
    }

    /// Asks for the next reference of the centre's chain.
    var chainCommands: [PackageProcedureCommand] {
        kind == .sandbox ? placeReference.map { [.seekNextPlace(after: $0.key)] } ?? [] : []
    }

    mutating func handleNextPlace(_ step: PackagePlaceStep?) -> [PackageProcedureCommand] {
        place.next = step
        place.secondsLeft = step?.seconds ?? 0
        return []
    }

    /// Moves the centre on once the idle time of its reference passed.
    mutating func advanceChain(by delta: Float) -> [PackageProcedureCommand] {
        guard let next = place.next else { return [] }
        place.secondsLeft -= delta
        guard place.secondsLeft <= 0 else { return [] }
        place.next = nil
        place.reference = next.reference
        place.center = next.point
        place.isNew = true
        sandbox.offersSecondsLeft = 0
        return chainCommands
    }
}
