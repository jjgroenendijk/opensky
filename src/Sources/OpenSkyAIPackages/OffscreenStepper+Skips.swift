// What only a skip of time does to a cheap procedure
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

extension OffscreenStepper {
    /// A Wait without a time ends after this long.
    static let skippedWaitSeconds: Float = 10
    /// With this much time left, a patrol stays where it is.
    private static let longestPatrolSeconds: Float = 25 * 3600
    /// Keeps a patrol of markers in one point, with no idle time, from turning for ever.
    private static let mostPatrolStops = 1000

    /// Puts the actor on one marker after the other, and takes the time of each way and of
    /// each idle off the time that passed.
    mutating func skipPatrol(
        _ machine: inout PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard
            machine.setup.destination != nil,
            let stops = session.target(of: leaf)
                .map({ world.offscreenPatrol(from: $0, actor: session.actor) }), !stops.isEmpty
        else { return .failure }
        var left = elapsed
        for _ in 0 ..< Self.mostPatrolStops {
            guard left > 0, left < Self.longestPatrolSeconds else { return nil }
            guard let stop = stops.first(where: { $0.place.point == machine.patrolGoal }) else {
                return .failure
            }
            if let idle = machine.timer {
                machine.timer = idle - left
                guard idle <= left else { return nil }
                left -= idle
                machine.timer = nil
                guard machine.goToNextStop() else { return .success }
            } else {
                guard let way = flightSeconds(to: stop.place) ?? walkSeconds(to: stop.place)
                else { return nil }
                left -= way
                put(at: stop.place)
                machine.timer = stop.seconds
            }
        }
        return nil
    }

    /// The time of the route to `goal`, without the way through a load door. Nil without a
    /// route.
    private func walkSeconds(to goal: OffscreenPlace) -> Float? {
        guard speed > 0 else { return nil }
        guard !here.isInside(goal, within: OffscreenWalk.smallestRadius) else { return 0 }
        guard let points = world.offscreenPath(of: session.actor, to: goal) else { return nil }
        var length: Float = 0
        var last = here.point
        for point in points {
            if !point.isArrival {
                length += simd_distance(last, point.place.point)
            }
            last = point.place.point
        }
        return length / speed
    }
}
