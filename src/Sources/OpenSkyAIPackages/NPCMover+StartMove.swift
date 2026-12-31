// A walker at the start of a path tries a start-moving animation before it turns in place
// (docs/skyrim/ai/static-pathing-patrols.md#start-moving-animation).

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// True while the walker stands for its start-moving animation: while the clips load,
    /// and while the chosen one plays and its root motion moves the walker.
    mutating func holdsForStartMove(frameTime: Float, world: NPCMovementWorld) -> Bool {
        if case let .playing(seconds) = startMove {
            let left = seconds - max(frameTime, 0)
            startMove = left > 0 ? .playing(seconds: left) : nil
            if left <= 0 {
                world.startMoves?.release(actor)
            }
            return left > 0
        }
        if case let .loading(clip) = startMove, let hooks = world.startMoves {
            return playsStartMove(clip, hooks: hooks)
        }
        guard
            startTurn == .unchecked, let hooks = world.startMoves, !isSwimming, hop == nil,
            waypointIndex < path.waypoints.count
        else {
            startMove = nil
            return false
        }
        guard let clips = hooks.clips(actor, pathingFacts) else {
            startMove = .waiting
            return true
        }
        startMove = nil
        guard !clips.isEmpty else {
            startMoveCheck = "no clips"
            return false
        }
        let feet = controller.feetPosition
        let walker = NPCStartMoveWalker(
            position: SIMD2(feet.x, feet.y), yaw: yaw,
            deceleration: startMoveDeceleration, goalSpeed: 0
        )
        let ahead = path.waypoints[waypointIndex...].map { SIMD2($0.x, $0.y) }
        guard let chosen = NPCStartMoveChoice.choose(clips, walker: walker, path: ahead) else {
            startMoveCheck = "none of \(clips.count) fits"
            return false
        }
        return playsStartMove(chosen, hooks: hooks)
    }

    /// The walker stands until the clip set of the chosen idle is there, with no time limit.
    /// When its graph refuses the idle, it walks without the normal turn.
    private mutating func playsStartMove(
        _ clip: NPCStartMoveClip, hooks: NPCStartMoveHooks
    ) -> Bool {
        switch hooks.prepare(actor, clip.event) {
        case .missing:
            startMove = nil
            startMoveCheck = "no clip set for \(clip.event)"
            return false
        case .loading:
            startMove = .loading(clip)
            return true
        case .ready: break
        }
        startTurn = .done
        guard hooks.play(actor, clip.event) else {
            hooks.release(actor)
            startMove = nil
            startMoveCheck = "graph refused \(clip.event)"
            return false
        }
        startMove = .playing(seconds: clip.seconds)
        startMoveCheck = "played \(clip.event)"
        return true
    }

    /// The pathing values the Path Start conditions read while the walker still stands:
    /// the direction of the path's curve, else the leg to the next waypoint.
    private var pathingFacts: ReferenceMotionFacts {
        var facts = motionFacts
        let feet = controller.feetPosition
        let leg = path.waypoints[waypointIndex] - feet
        let direction = follower.steer(from: feet)
        facts.pathTarget = path.waypoints[waypointIndex]
        facts.velocity = .zero
        facts.pathingCheck = PathingCheckValues(
            pathDirection: direction == .zero ? SIMD2(leg.x, leg.y) : direction,
            targetSpeed: speed(of: gait)
        )
        return facts
    }

    /// The walk speed lost per second over the race's deceleration time; 0 without one,
    /// which skips the end-speed test.
    private var startMoveDeceleration: Float {
        guard let ramp = movementSpeeds.ramp, ramp.decelerationTime > 0 else { return 0 }
        return speed(of: .walk) / ramp.decelerationTime
    }
}
