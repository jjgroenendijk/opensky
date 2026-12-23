// The Activate procedure: its reach, the wait at the target, and its count
// (docs/skyrim/ai/activate-procedure.md).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// What an Activate knows of a target that is not the actor itself.
nonisolated struct PackageActivateTarget: Equatable, Sendable {
    var isActor = false
    /// The reach a light or a map marker adds.
    var extraReach: Float = 0
    /// A heading marker or an idle marker.
    var hasEndHeading = false
}

nonisolated extension PackageProcedureMachine {
    /// Activate's count left, after the activations this machine made.
    var activationsLeft: Int {
        setup.activationCount - activations
    }

    /// An ordinary target waits this long after the activate action.
    static let activateWaitSeconds: Float = 1
    /// The reach of an ordinary target across and in height, without its extra reach.
    static let activateReach: Float = 300
    static let activateHeight: Float = 200
    /// How closely an actor faces an ordinary target at the end of its walk.
    static let activateFacing: Float = 5 * .pi / 180

    /// Whether the walk of an Activate or an Acquire is near enough to its target to end.
    func isInActivateReach(_ feet: SIMD3<Float>) -> Bool {
        state == .moving && !usesFurniture && reachesTarget(from: feet)
    }

    private func reachesTarget(from feet: SIMD3<Float>) -> Bool {
        guard let target = destination else { return false }
        let across = simd_distance(SIMD2(feet.x, feet.y), SIMD2(target.x, target.y))
        let extra = extraReach
        return across <= Self.activateReach + extra
            && abs(feet.z - target.z) <= Self.activateHeight + extra
    }

    /// An actor, a seat, and an idle marker are walked to with a facing.
    var activatesWithFacing: Bool {
        (setup.sitsInTarget && targetIndex == 0) || activateTarget?.isActor == true
            || activateTarget?.hasEndHeading == true
    }

    private var activateTarget: PackageActivateTarget? {
        setup.activateTargets.indices.contains(targetIndex)
            ? setup.activateTargets[targetIndex] : nil
    }

    /// An actor as target is not counted.
    var activatesActor: Bool {
        kind == .activate && !usesFurniture && activateTarget?.isActor == true
    }

    /// Activates the actor again at each update, and walks to it when it is out of reach.
    mutating func activateActorAgain(from feet: SIMD3<Float>) -> [PackageProcedureCommand] {
        if reachesTarget(from: feet) {
            return activateTargetNow()
        }
        return destination.map { move(to: $0) } ?? []
    }

    var extraReach: Float {
        activateTarget?.extraReach ?? 0
    }

    /// The target whose place a walking Activate or Acquire follows.
    var followedTarget: ReferenceKey? {
        guard
            kind == .activate || kind == .acquire, !usesFurniture,
            state == .moving || state == .facing || (state == .complete && activatesActor)
        else { return nil }
        return setup.targets.indices.contains(targetIndex) ? setup.targets[targetIndex] : nil
    }

    mutating func handleActivateEvent(
        _ event: PackageProcedureEvent
    ) -> [PackageProcedureCommand] {
        if case let .targetMoved(point) = event {
            return follow(target: point)
        }
        return handleFaced()
    }

    /// The walk is planned again once the target is far enough from the walk's goal.
    private mutating func follow(target point: SIMD3<Float>) -> [PackageProcedureCommand] {
        guard followedTarget != nil, point != destination else { return [] }
        movedTarget = point
        let slack = min(
            Self.replanShare * (Self.activateReach + extraReach), Self.activateReach
        )
        guard state == .moving, let lastGoal, simd_distance(lastGoal, point) > slack else {
            return []
        }
        return move(to: point)
    }

    /// The share of its reach that a target may move before its walk is planned again.
    private static let replanShare: Float = 0.75

    /// Where an Activate in reach turns to.
    var facingPoint: SIMD3<Float>? {
        state == .facing ? destination : nil
    }

    private var usesFurniture: Bool {
        setup.sitsInTarget && targetIndex == 0
    }

    /// At the target: furniture is used, and any other target is activated after the turn
    /// and the wait.
    mutating func arriveToActivate() -> [PackageProcedureCommand] {
        guard setup.targets.indices.contains(targetIndex) else {
            state = .failed
            return []
        }
        if usesFurniture {
            state = .sittingDown
            return [.sit]
        }
        state = .facing
        return [.stop]
    }

    private mutating func handleFaced() -> [PackageProcedureCommand] {
        guard state == .facing else { return [] }
        guard activateTarget?.isActor != true else { return activateTargetNow() }
        state = .preparing(secondsRemaining: Self.activateWaitSeconds)
        return setup.targets.indices.contains(targetIndex)
            ? [.playActivate(setup.targets[targetIndex])] : []
    }

    mutating func activateTargetNow() -> [PackageProcedureCommand] {
        if kind == .acquire {
            return takeFind()
        }
        guard setup.targets.indices.contains(targetIndex) else {
            state = .failed
            return []
        }
        return act(.activate(setup.targets[targetIndex]))
    }

    /// The actor sits in its furniture: one use is counted, and the procedure is done.
    mutating func countFurnitureUse() -> [PackageProcedureCommand] {
        activations += 1
        state = .seated
        return []
    }

    /// A refused activation counts too, and is not tried again. With count left the actor
    /// goes to the next entry of its object list; without one the procedure fails.
    ///
    /// An actor is not counted: it is tried on each update until one try succeeds.
    mutating func activationCounted(_ result: PackageActionResult) -> [PackageProcedureCommand] {
        if activatesActor {
            if case .activated = result {
                state = .complete
            } else {
                state = .preparing(secondsRemaining: 0)
            }
            return []
        }
        let items = if case let .activated(count) = result { count } else { 1 }
        activations += min(activationsLeft, items)
        guard activationsLeft > 0 else {
            state = .complete
            return []
        }
        let points = setup.targetPoints
        guard
            let next = setup.targets.indices.first(where: {
                $0 > targetIndex && points.indices.contains($0) && points[$0] != nil
            })
        else {
            state = .failed
            return []
        }
        targetIndex = next
        movedTarget = nil
        // A later target gets no action, no wait, and no new walk.
        state = .preparing(secondsRemaining: 0)
        return []
    }
}
