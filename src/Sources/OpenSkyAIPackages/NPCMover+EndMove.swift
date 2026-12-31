// A walker chooses on its way how it turns to the goal facing, and loads the clips for it
// (docs/skyrim/ai/path-animations.md#animation-at-the-end-of-a-path).

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// A walker that stands chooses this much of a point early.
    static let earlyShare: Float = 0.1

    /// Reads the Path End list once, in the middle of the last stretch. `speed` is the speed
    /// before this step.
    mutating func chooseEndMove(speed: Float, world: NPCMovementWorld) {
        guard
            endMove == nil, startTurn == .done, let hooks = world.pathClips,
            let facing = limits.goalFacing, !isCombat, facePoint == nil, !isSwimming, hop == nil,
            limits.flight == nil, waypointIndex < path.waypoints.count,
            nextStop == path.waypoints.count - 1
        else { return }
        let start = lastStretchStart ?? follower.progress
        lastStretchStart = start
        guard
            isAtChoice(from: start, speed: speed),
            let clips = hooks.endClips(actor, endFacts(toward: facing)) else { return }
        guard let clip = clips.first else {
            (endMove, endMoveCheck) = (.normalTurn, "no clips")
            return
        }
        if hooks.prepare(actor, clip.event) == .missing {
            (endMove, endMoveCheck) = (.normalTurn, "no clip set for \(clip.event)")
        } else {
            (endMove, endMoveCheck) = (.clip(clip), "chose \(clip.event)")
        }
    }

    /// The turn at the goal, for an actor that has arrived.
    var endTurn: NPCPathEndTurn? {
        guard let endMove, let facing = limits.goalFacing else { return nil }
        let hasWalked = lastStep.map { simd_length($0.wanted) > 0 } ?? false
        return NPCPathEndTurn(
            choice: endMove, yaw: atan2f(facing.y, facing.x),
            place: limits.endsExactly && hasWalked ? SIMD2(path.target.x, path.target.y) : nil,
            goalRadius: goalRadius
        )
    }

    private func isAtChoice(from start: Float, speed: Float) -> Bool {
        let end = follower.progress(
            within: max(goalRadius - NPCPathEnd.endDistance, 0), of: path.waypoints.count - 1
        )
        let left = (start + end) / 2 - follower.progress
        guard left > 0 else { return true }
        guard speed < NPCPathEnd.endSpeed else { return false }
        let next = path.waypoints[waypointIndex], feet = controller.feetPosition
        let stretch = simd_distance(follower.stretches[follower.stretch].start, next)
        let isNear = left * stretch <= NPCPathEnd.endDistance
            && simd_distance(feet, next) < stretch
        return left <= Self.earlyShare || isNear
    }

    /// The conditions read the walk as if it had come to the path's end.
    private func endFacts(toward facing: SIMD2<Float>) -> ReferenceMotionFacts {
        var facts = motionFacts
        let way = follower.direction(at: path.waypoints.count - 1)
        if way != .zero {
            facts.rotation.z = NPCYawMath.heading(fromYaw: atan2f(way.y, way.x))
        }
        let heading = facts.rotation.z
        facts.pathTarget = path.target
        facts.velocity = SIMD3(sin(heading), cos(heading), 0) * askedPace.speed
        facts.pathingCheck = PathingCheckValues(pathDirection: facing, targetSpeed: 0)
        return facts
    }
}
