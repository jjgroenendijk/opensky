// One Wandering activity of a sandbox: walk to a random point, wait, and walk again until
// its game hours run out (docs/skyrim/ai/sandbox.md#wandering).

import simd

/// What lasts over all the walks of one Wandering activity.
nonisolated struct SandboxWander: Equatable, Sendable {
    /// The whole activity's rolled length, in game hours.
    let length: Float
    /// Real seconds the actor still stands before its next walk.
    var secondsLeft: Float
}

nonisolated extension PackageProcedureMachine {
    /// A walk of a Wandering activity goes on, so the activity's clock runs too.
    var walksWhileWandering: Bool {
        state == .moving && sandbox.wander != nil && !sandbox.returnsToCentre
    }

    /// The highest Energy there is, with which the actor never waits.
    private static let highestEnergy: Float = 100

    private mutating func rollWanderWait() -> Float {
        (Self.highestEnergy - sandboxSetup.ownEnergy) / 2 * randomUnit()
    }

    mutating func noteWandering() {
        let wait = rollWanderWait()
        sandbox.wander = SandboxWander(length: sandbox.hoursLeft, secondsLeft: wait)
    }

    /// The actor stands again, at the end of a walk or where a walk failed.
    mutating func standWhileWandering() -> [PackageProcedureCommand] {
        let wait = rollWanderWait()
        sandbox.wander?.secondsLeft = wait
        state = .sandboxing(.wandering)
        return []
    }

    /// Counts the wait down in real seconds.
    mutating func advanceWandering(by delta: Float) -> [PackageProcedureCommand] {
        guard
            state == .sandboxing(.wandering), sandboxSetup.wanders, let wander = sandbox.wander
        else { return [] }
        sandbox.wander?.secondsLeft = wander.secondsLeft - delta
        return wander.secondsLeft - delta > 0 ? [] : move(to: nextSandboxWanderPoint())
    }

    /// The end of any walk of a sandbox.
    mutating func arriveInSandbox() -> [PackageProcedureCommand] {
        if let seat = sandbox.seat {
            return sitInSandboxSeat(seat)
        }
        if sandbox.returnsToCentre {
            return arriveBackAtCentre()
        }
        if walksWhileWandering {
            return standWhileWandering()
        }
        return beginSandboxActivity(sandbox.marker == nil ? .wandering : .idleMarker)
    }

    /// An actor outside its place that picks wandering first walks to the centre. Nil for
    /// an actor inside.
    mutating func wanderFromOutside() -> [PackageProcedureCommand]? {
        guard let feet = sandbox.feet, !isInPlace(feet) else { return nil }
        return beginSandboxActivity(.wandering) + returnToCentre()
    }

    /// Back inside the place, an actor that picked wandering starts it with no wait. Any
    /// other actor picks an activity at once.
    mutating func arriveBackAtCentre() -> [PackageProcedureCommand] {
        guard let wander = sandbox.wander else { return [.stop] + seekActivities() }
        sandbox.returnsToCentre = false
        sandbox.hoursLeft = wander.length
        sandbox.wander?.secondsLeft = 0
        state = .sandboxing(.wandering)
        return [.stop]
    }

    /// Up to the radius away, within 45 degrees of the way back to the centre.
    mutating func nextSandboxWanderPoint() -> SIMD3<Float> {
        let from = sandbox.feet ?? sandboxSetup.start
        let angle = atan2(center.y - from.y, center.x - from.x)
            + (randomUnit() * 2 - 1) * Float.pi / 4
        let distance = radius * randomUnit()
        return SIMD3(from.x + cos(angle) * distance, from.y + sin(angle) * distance, center.z)
    }
}
