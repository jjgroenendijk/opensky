// The Activate procedure: its reach, the wait at the target, and its count
// (docs/skyrim/ai/activate-procedure.md).

import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// Activate's count left, after the activations this machine made.
    var activationsLeft: Int {
        setup.activationCount - activations
    }

    /// An ordinary target waits this long after the activate action.
    static let activateWaitSeconds: Float = 1
    /// The reach of an ordinary target across and in height, without its bound radius.
    static let activateReach: Float = 300
    static let activateHeight: Float = 200
    /// How closely an actor faces an ordinary target at the end of its walk.
    static let activateFacing: Float = 5 * .pi / 180

    /// Whether the walk of an Activate is near enough to its target to end.
    func isInActivateReach(_ feet: SIMD3<Float>) -> Bool {
        guard state == .moving, !usesFurniture, let target = destination else { return false }
        let across = simd_distance(SIMD2(feet.x, feet.y), SIMD2(target.x, target.y))
        return across <= Self.activateReach && abs(feet.z - target.z) <= Self.activateHeight
    }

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

    mutating func handleFaced() -> [PackageProcedureCommand] {
        guard state == .facing else { return [] }
        state = .preparing(secondsRemaining: Self.activateWaitSeconds)
        return []
    }

    mutating func activateTarget() -> [PackageProcedureCommand] {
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
    mutating func activationCounted(_ result: PackageActionResult) -> [PackageProcedureCommand] {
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
        state = .ready
        return start()
    }
}
