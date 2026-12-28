// The place of a running procedure follows its reference: a Travel walks again, and a
// sandbox measures from the new centre at once (docs/skyrim/ai/package-schedules.md).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// The place a procedure works at, once it left the one in its setup.
nonisolated struct PackagePlaceProgress: Equatable, Sendable {
    var center: SIMD3<Float>?
    var reference: PackagePlaceReference?
    /// Where the sandbox's centre goes next, and the seconds until the chain starts. The
    /// seconds are nil until the first centre is read.
    var next: PackagePlaceStep?
    var secondsLeft: Float?
    /// The centre changed along its chain, and the actor was not checked against it yet.
    var isNew = false
    /// The actor stands in another cell or worldspace than the place, where no distance
    /// to it means anything.
    var isElsewhere = false
    /// The last walk to the place ended there, and nothing moved the actor since. An actor that
    /// is still outside, such as a rider high in its saddle, asks for no new walk then.
    var walkIsDone = false
}

nonisolated extension PackageProcedureMachine {
    /// How far the reference may be from the goal before a Travel asks for a new path.
    private static let goalSlack: Float = 300
    private static let actorGoalSlack: Float = 100
    /// A walk back to a sandbox's centre ends no closer than this to it.
    private static let minimumReturnRadius: Float = 35

    var placeReference: PackagePlaceReference? {
        place.reference ?? setup.placeReference
    }

    /// Whether the machine must hear that its reference stands at `point`.
    func needsPlace(_ point: SIMD3<Float>) -> Bool {
        state != .failed && (place.isNew || point != center)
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
        switch state {
        case .sandboxing:
            sandbox.feet = actor
            return leavePlaceWhenOutside() ?? []
        case .moving:
            guard let goal = lastGoal, !isNearPlace(goal) else { return [] }
            sandbox.goesBack = nil
            return leaveSandboxPlace() + returnToCentre()
        default:
            return []
        }
    }

    mutating func returnToCentre() -> [PackageProcedureCommand] {
        sandbox.returnsToCentre = true
        return move(to: center)
    }

    /// The walk back to a sandbox's centre ends inside its radius.
    func isBackAtCentre(_ feet: SIMD3<Float>) -> Bool {
        state == .moving && sandbox.returnsToCentre && isBackInReach(feet)
    }

    /// Where a walk back to the centre ends. A place smaller than this counts as reached too.
    func isBackInReach(_ feet: SIMD3<Float>) -> Bool {
        guard !place.isElsewhere else { return false }
        let settings = sandboxSetup.settings
        let offset = feet - center
        return simd_length(SIMD2(offset.x, offset.y)) <= max(searchRadius, Self.minimumReturnRadius)
            && offset.z >= settings.cylinderBottom && offset.z <= settings.cylinderTop
    }

    /// The linked reference of the place is gone and the link gives no other.
    mutating func handlePlaceLost() -> [PackageProcedureCommand] {
        var commands: [PackageProcedureCommand] = []
        if case let .sandboxing(activity) = state {
            commands = endSandboxActivity(activity)
        } else if state == .moving {
            commands = leaveSandboxPlace() + [.stop]
        }
        if let warnedIntruder {
            commands.append(.act(.endWarning(warnedIntruder, sheathes: true)))
        }
        state = .failed
        return commands
    }

    /// Asks for the next reference of the centre's chain.
    var chainCommands: [PackageProcedureCommand] {
        kind == .sandbox ? placeReference.map { [.seekNextPlace(after: $0.key)] } ?? [] : []
    }

    /// Only the first centre's idle time counts. Without one the centre stays.
    mutating func handleNextPlace(_ step: PackagePlaceStep?) -> [PackageProcedureCommand] {
        place.next = step
        if place.secondsLeft == nil {
            place.secondsLeft = step?.seconds ?? .infinity
        }
        return []
    }

    /// Real time runs out for the list of the last pick and for the first centre. A meal
    /// asks for its idle until one plays.
    mutating func advanceSandbox(by delta: Float) -> [PackageProcedureCommand] {
        sandbox.offersSecondsLeft = max(0, sandbox.offersSecondsLeft - delta)
        place.secondsLeft = place.secondsLeft.map { max(0, $0 - delta) }
        guard state == .sandboxing(.eatStanding) else { return advanceWandering(by: delta) }
        return sandbox.eats ? [] : [.eat(.defaultFood)]
    }

    /// An activity ended: after the first centre's idle time each end moves the centre on
    /// by one link.
    mutating func moveAlongChain() -> [PackageProcedureCommand] {
        guard let next = place.next, place.secondsLeft == 0 else { return [] }
        place.next = nil
        place.reference = next.reference
        place.center = next.point
        place.isNew = true
        sandbox.offersSecondsLeft = 0
        return chainCommands
    }
}
