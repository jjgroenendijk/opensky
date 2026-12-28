// How near to its goal each procedure's walk counts as there, and which walks ask for a
// facing. See docs/skyrim/ai/velocity-obstacles.md#the-goal-circle and
// docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// A Wander's point is reached this many body radii away.
    static let wanderPointRadii: Float = 2.5

    /// The goal radius of the walk to `lastGoal`; nil for the actor's default.
    var goalRadius: PackageGoalRadius? {
        switch kind {
        case .travel, .escort:
            .units(radius)
        case .wander where lastGoal == center:
            .units(radius)
        case .wander:
            .bodyRadii(Self.wanderPointRadii)
        case .sandbox where sandbox.returnsToCentre:
            .units(max(radius, NavigationPathQuery.actorGoalRadius))
        case .follow:
            .units(setup.near)
        case .patrol:
            patrolMarker.map { .units($0.radius) }
        default:
            nil
        }
    }

    /// The marker a patrol walks to.
    private var patrolMarker: PatrolMarker? {
        setup.patrolMarkers.first { $0.point == lastGoal }
    }

    /// The actor it follows or walks up to, which it does not steer round.
    var approachedActor: ReferenceKey? {
        switch kind {
        case .follow, .followTo, .forceGreet, .dialogueActivate: setup.watched
        default: nil
        }
    }

    /// The known facing at `lastGoal`, a unit vector.
    var goalFacing: SIMD2<Float>? {
        switch kind {
        case .travel, .flee: placeReference?.endHeading.map { SIMD2(heading: $0) }
        case .patrol: patrolMarker.flatMap { $0.asksFacing ? SIMD2(heading: $0.heading) : nil }
        default: nil
        }
    }

    /// Whether the walk to `lastGoal` ends with a facing.
    var asksFacing: Bool {
        switch kind {
        case .follow, .wander, .useIdleMarker:
            true
        case .travel, .flee:
            placeReference?.endHeading != nil
        case .patrol:
            patrolMarker?.asksFacing == true
        case .activate:
            activatesWithFacing
        default:
            false
        }
    }
}
