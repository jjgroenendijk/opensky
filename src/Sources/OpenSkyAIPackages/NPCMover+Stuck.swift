// How a walker ends a walk it cannot finish: stuck, held by actors, or at the end of a path
// that stops short of its goal. See docs/skyrim/ai/failed-paths.md.

import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// Notes the last step in the stuck window and ends the walk when the walker is stuck.
    mutating func checkStuck(
        frameTime: Float, world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) {
        guard let step = lastStep, pathLeft > capsule.radius / 2 else { return }
        if let ground = controller.groundMaterial, configuration.stairMaterials.contains(ground) {
            return
        }
        let wanted = plannedMove(of: step)
        let feet = controller.feetPosition
        switch stuckCheck.note(
            wanted: wanted, moved: step.moved, seconds: frameTime, limits: stuckLimits
        ) {
        case .free:
            return
        case .smallMove where !isAtGoal && hasLeftNavmesh(world: world):
            fail(.stuck, emissions: &emissions)
        case .stuck where !isAtGoal:
            let zone = NPCStuckCheck.zone(
                feet: feet, wantedPlace: feet - step.moved + wanted, radius: capsule.radius
            )
            fail(.stuck, zone: zone, emissions: &emissions)
        case .stuck, .smallMove:
            if isAtGoal {
                finish(.arrived, reason: .arrival, emissions: &emissions)
            }
        }
    }

    /// The move the step asked for, along the slope of the path to the next point.
    private func plannedMove(of step: NPCMoveStepReadout) -> SIMD3<Float> {
        let length = simd_length(step.wanted)
        guard length > 0, path.waypoints.indices.contains(waypointIndex) else {
            return SIMD3(step.wanted, 0)
        }
        let before = controller.feetPosition - step.moved
        let left = path.waypoints[waypointIndex] - before
        let across = simd_length(SIMD2(left.x, left.y))
        return SIMD3(step.wanted, across > length ? left.z / across * length : 0)
    }

    /// Inside the goal radius, seen from above, and near the goal's height. Only the last leg
    /// of a complete path ends at the goal; the end of any other leg is a path point.
    var isAtGoal: Bool {
        guard !path.isIncomplete, doorAhead == nil else { return false }
        let offset = path.target - controller.feetPosition
        return simd_length(SIMD2(offset.x, offset.y)) <= goalRadius
            && abs(offset.z) < NPCStuckCheck.arrivalHeight
    }

    /// The walker stands on another navmesh than the point it walks to.
    private func hasLeftNavmesh(world: NPCMovementWorld) -> Bool {
        guard path.waypoints.indices.contains(waypointIndex) else { return false }
        return world.navmeshAt(controller.feetPosition)
            != world.navmeshAt(path.waypoints[waypointIndex])
    }

    /// Ends the walk at the end of its path: as arrived, unless the search did not reach the
    /// goal. A fighter's path may stop short on purpose.
    mutating func endPath(emissions: inout NPCMoverEmissions) {
        if path.isIncomplete, !isCombat {
            fail(.shortPath, emissions: &emissions)
        } else {
            finish(.arrived, reason: .arrival, emissions: &emissions)
        }
    }

    /// The window's limits, from how fast the walker goes and how fast it wants to go.
    private var stuckLimits: NPCStuckCheck.Limits {
        guard let step = lastStep, let ramp = currentRamp else {
            return NPCStuckCheck.Limits(radius: capsule.radius)
        }
        return NPCStuckCheck.Limits(
            radius: capsule.radius, speed: raceRamp.speed, wantedSpeed: step.speed,
            rates: raceRamp.rates(ramp, run: speed(of: .run))
        )
    }

    /// The flat length of the path still to walk.
    var pathLeft: Float {
        let line = [controller.feetPosition] + path.waypoints.dropFirst(waypointIndex)
        return zip(line, line.dropFirst()).reduce(Float(0)) { sum, leg in
            sum + simd_distance(SIMD2(leg.0.x, leg.0.y), SIMD2(leg.1.x, leg.1.y))
        }
    }

    /// The next load door on the path.
    private var doorAhead: SIMD3<Float>? {
        path.doorCrossings.map(\.waypointIndex).first { $0 >= waypointIndex }
            .flatMap { path.waypoints.indices.contains($0) ? path.waypoints[$0] : nil }
    }

    /// Ends the walk with a path that failed.
    mutating func fail(
        _ cause: NPCPathFailure.Cause, zone: NavigationAvoidZone? = nil,
        emissions: inout NPCMoverEmissions
    ) {
        var failure = NPCPathFailure(
            cause: cause, feet: controller.feetPosition, cell: currentCell,
            goal: requestedGoal, start: requestStart, zone: zone, isCombat: isCombat
        )
        failure.door = doorAhead
        failure.targetSpace = targetSpace
        self.failure = failure
        finish(.gaveUp, reason: .giveUp, emissions: &emissions)
    }
}
