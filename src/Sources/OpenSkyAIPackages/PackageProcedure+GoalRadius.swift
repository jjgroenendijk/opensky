// How near to its goal each procedure's walk counts as there, and which walks ask for a
// facing. See docs/skyrim/ai/velocity-obstacles.md#the-goal-circle and
// docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check.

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
        default:
            nil
        }
    }
}
