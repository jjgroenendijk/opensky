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
            return left > 0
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
        guard hooks.play(actor, chosen.event) else {
            startMoveCheck = "graph refused \(chosen.event)"
            return false
        }
        startTurn = .done
        startMove = .playing(seconds: chosen.seconds)
        startMoveCheck = "played \(chosen.event)"
        return true
    }

    /// The pathing values the Path Start conditions read while the walker still stands:
    /// the curve's direction on a static path, else the leg to the next waypoint.
    private var pathingFacts: ReferenceMotionFacts {
        var facts = motionFacts
        let feet = controller.feetPosition
        let leg = path.waypoints[waypointIndex] - feet
        var probe = curve
        let direction = probe?.steer(from: SIMD2(feet.x, feet.y)).direction
        facts.pathTarget = path.waypoints[waypointIndex]
        facts.velocity = .zero
        facts.pathingCheck = PathingCheckValues(
            pathDirection: direction ?? SIMD2(leg.x, leg.y), targetSpeed: speed(of: gait)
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
