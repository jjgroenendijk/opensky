// A walker at the start of a path tries a start-moving animation before it turns in place
// (docs/skyrim/ai/static-pathing-patrols.md#start-moving-animation).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// An actor that cannot move sideways plays no start animation past this turn while it
    /// keeps its face on a target.
    static let widestFacedTurn: Float = 160 * .pi / 180

    /// Whether the clip of the start animation moves the walker.
    var playsStartClip: Bool {
        if case .playing = startMove { true } else { false }
    }

    /// Whether a clip set that was asked for ahead is still in use.
    var usesClipSet: Bool {
        if case .clip = endMove { return true }
        return switch startMove {
        case .loading, .playing: true
        case .waiting, nil: false
        }
    }

    var movesSideways: Bool {
        movementSpeeds.speeds?.movesSideways ?? true
    }

    /// The step of a walker in its start animation: it stands while the clips load, and the
    /// chosen clip then moves and turns it. Nil when it walks.
    mutating func startMoveStep(
        frameTime: Float, world: NPCMovementWorld
    ) -> NPCMoverStepPlan? {
        clipStep = nil
        if case let .playing(motion) = startMove {
            return clipStep(of: motion, frameTime: frameTime)
        }
        guard holdsForStartMove(world: world) else { return nil }
        raceRamp.speed = 0
        return NPCMoverStepPlan(speed: 0, gait: gait, yaw: yaw)
    }

    /// The walk goes on with the speed the clip ends at.
    private mutating func clipStep(
        of motion: ClipMotion, frameTime: Float
    ) -> NPCMoverStepPlan {
        var motion = motion
        let (step, heading) = motion.advance(by: frameTime)
        clipStep = step
        let speed = frameTime > 0 ? simd_length(step) / frameTime : raceRamp.speed
        raceRamp.speed = motion.isFinished ? motion.endSpeed : speed
        raceRamp.turnController = AngleController()
        startMove = motion.isFinished ? nil : .playing(motion)
        return NPCMoverStepPlan(speed: speed, gait: gait, yaw: heading)
    }

    private mutating func holdsForStartMove(world: NPCMovementWorld) -> Bool {
        if case let .loading(clip) = startMove, let hooks = world.pathClips {
            return playsStartMove(clip, hooks: hooks)
        }
        guard
            startTurn == .unchecked, let hooks = world.pathClips, !isSwimming, hop == nil,
            waypointIndex < path.waypoints.count, mayStartMove
        else {
            startMove = nil
            return false
        }
        guard let clips = hooks.startClips(actor, startFacts) else {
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
        let stop = nextStop
        let endsAtGoal = stop == path.waypoints.count - 1 && !followsStaticPath
        guard
            let chosen = NPCStartMoveChoice.choose(
                clips, walker: walker, path: follower.points(through: stop),
                goalRadius: endsAtGoal ? goalRadius : 0
            )
        else {
            startMoveCheck = "none of \(clips.count) fits"
            return false
        }
        return playsStartMove(chosen, hooks: hooks)
    }

    /// The walker stands until the clip set of the chosen idle is there, with no time limit.
    /// When its graph refuses the idle, it walks without the normal turn.
    private mutating func playsStartMove(
        _ clip: NPCPathClip, hooks: NPCPathClipHooks
    ) -> Bool {
        startMove = nil
        switch hooks.prepare(actor, clip.event) {
        case .missing:
            startMoveCheck = "no clip set for \(clip.event)"
            return false
        case .loading:
            startMove = .loading(clip)
            return true
        case .ready: break
        }
        startTurn = .done
        guard hooks.play(actor, clip.event) else {
            startMoveCheck = "graph refused \(clip.event)"
            return false
        }
        startMove = .playing(startMotion(of: clip))
        startMoveCheck = "played \(clip.event)"
        return true
    }

    /// The clip ends on the path, as far along it as it travels, in the path's direction.
    private func startMotion(of clip: NPCPathClip) -> ClipMotion {
        let feet = controller.feetPosition
        let end = follower.place(after: simd_length(clip.track.travel))
        let heading = SIMD2(cosf(yaw), sinf(yaw))
        return ClipMotion(
            clip.track, from: ClipPlace(position: SIMD2(feet.x, feet.y), yaw: yaw),
            to: ClipPlace(
                position: SIMD2(end.point.x, end.point.y),
                yaw: end.direction == .zero ? yaw : atan2f(end.direction.y, end.direction.x)
            ),
            flow: ClipMotion.Flow(
                startVelocity: heading * raceRamp.speed,
                endVelocity: end.direction * startTargetSpeed,
                startTurnRate: raceRamp.turnController.rate
            )
        )
    }

    /// Whether the list is read at all: at a stand for any angle, and on the move only for a
    /// wide turn of an actor that cannot step aside.
    private var mayStartMove: Bool {
        let way = startDirection
        let turn = abs(remainder(atan2f(way.y, way.x) - yaw, 2 * .pi))
        if raceRamp.speed > NPCStartTurn.standingSpeed {
            guard !movesSideways, turn >= NPCStartTurn.startAngle else { return false }
        }
        return !isFacedWalk || !movesSideways && turn <= Self.widestFacedTurn
    }

    /// The direction of the path's curve where the walker stands, else of its next leg.
    private var startDirection: SIMD2<Float> {
        let feet = controller.feetPosition
        let direction = follower.steer(from: feet)
        let leg = path.waypoints[waypointIndex] - feet
        return direction == .zero ? SIMD2(leg.x, leg.y) : direction
    }

    /// The speed the path asks for; 0 before a bend tighter than the actor's own radius.
    private var startTargetSpeed: Float {
        let bend = follower.bends(within: 0).first?.radius ?? .infinity
        return bend < capsule.radius ? 0 : askedPace.speed
    }

    /// The pathing values the Path Start conditions read.
    private var startFacts: ReferenceMotionFacts {
        var facts = motionFacts
        let heading = facts.rotation.z
        facts.pathTarget = path.waypoints[waypointIndex]
        facts.velocity = SIMD3(sin(heading), cos(heading), 0) * raceRamp.speed
        facts.pathingCheck = PathingCheckValues(
            pathDirection: startDirection, targetSpeed: startTargetSpeed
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
