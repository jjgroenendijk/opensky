// A walker of a race with flags 2 `0x1` steers round moving actors by velocity obstacles,
// and stands to wait when no heading is clear. See docs/skyrim/ai/velocity-obstacles.md.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// The goal circle at the end of a leg that is not the path's last one.
    static let legEndRadius: Float = 10

    /// Steers this step round the watched actors: a new heading, a slower speed, or a stop.
    /// Returns the speed to walk at.
    mutating func steerByVelocityObstacles(
        speed: Float, frameTime: Float, world: NPCMovementWorld
    ) -> Float {
        steeredHeading = nil
        guard usesVelocityObstacles, speed > 0, waypointIndex < path.waypoints.count else {
            return speed
        }
        let feet = controller.feetPosition
        let flat = SIMD2(feet.x, feet.y)
        let waypoint = path.waypoints[waypointIndex]
        let remaining = SIMD2(waypoint.x, waypoint.y) - flat
        let direction = curveDirection.flatMap { simd_length($0) > 0 ? $0 : nil } ?? remaining
        guard simd_length(direction) > 0 else { return speed }
        let current = lastStep.map(\.speed) ?? 0
        var nearEdges = openEdges
        nearEdges.update(self, frameTime: frameTime, world: world)
        openEdges = nearEdges
        let walker = VelocityObstacleWalker(
            position: flat, radius: obstacleRadius, heading: simd_normalize(direction),
            pathDirection: follower.pathDirection == .zero
                ? simd_normalize(direction) : follower.pathDirection,
            speed: speed, forwardWalkSpeed: self.speed(of: .walk),
            stoppingSeconds: deceleration > 0 ? speed / deceleration : 0, goal: goalCircle
        )
        let decision = VelocityObstacleSteering.decide(
            walker,
            rank: rank(wanting: speed),
            obstacles: watchedObstacles(from: flat, currentSpeed: current, world: world),
            edges: { nearEdges.chains }
        )
        switch decision {
        case .keep:
            secondsBlockedByActors = 0
            return speed
        case let .steer(heading, steered):
            secondsBlockedByActors = 0
            steeredHeading = heading
            return steered
        case .wait:
            secondsBlockedByActors += max(frameTime, 0)
            return 0
        }
    }

    /// True when a velocity-obstacle walker walking straight along its path would hit a
    /// watched actor it gives way to within 1 s. Such a walker skips its start turn.
    func pathAheadMeetsActor(world: NPCMovementWorld) -> Bool {
        guard usesVelocityObstacles, waypointIndex < path.waypoints.count else { return false }
        let feet = controller.feetPosition
        let flat = SIMD2(feet.x, feet.y)
        let waypoint = path.waypoints[waypointIndex]
        let remaining = curveDirection.flatMap { simd_length($0) > 0 ? $0 : nil }
            ?? SIMD2(waypoint.x, waypoint.y) - flat
        guard simd_length(remaining) > 0 else { return false }
        let speed = speed(of: .walk)
        let walker = VelocityObstacleWalker(
            position: flat, radius: obstacleRadius, heading: simd_normalize(remaining),
            pathDirection: simd_normalize(remaining),
            speed: speed, forwardWalkSpeed: speed, stoppingSeconds: 0, goal: nil
        )
        let rank = rank(wanting: speed)
        return watchedObstacles(from: flat, currentSpeed: 0, world: world).contains {
            rank < $0.rank
                && VelocityObstacleSteering.hits(
                    walker,
                    velocity: walker.heading * speed,
                    obstacle: $0
                )
        }
    }

    /// A steered walker faces its path when its movement type steps sideways, else the
    /// heading it moves on.
    func facing(_ pathYaw: Float, frameTime: Float) -> Float {
        guard
            facedHeading == nil, let steeredHeading,
            movementSpeeds.speeds?.movesSideways == false
        else { return pathYaw }
        return NPCYawMath.turn(
            from: yaw, to: atan2f(steeredHeading.y, steeredHeading.x),
            maximum: movingTurnRate(gait: gait) * max(frameTime, 0)
        )
    }

    /// The watched actors as obstacles. The player counts only while this walker detects it.
    func watchedObstacles(
        from feet: SIMD2<Float>, currentSpeed: Float, world: NPCMovementWorld
    ) -> [VelocityObstacle] {
        NPCActorAvoidance.watched(
            from: feet, speed: currentSpeed, halfLength: avoidanceHalfSize.y,
            neighbours: avoidableNeighbours.filter {
                $0.key != .player || world.detectsPlayer(actor)
            }
        ).map { neighbour in
            VelocityObstacle(
                position: neighbour.position, velocity: neighbour.velocity,
                radius: NPCActorAvoidance.avoidRadius(of: neighbour),
                rank: Self.rank(of: neighbour)
            )
        }
    }

    static func rank(of neighbour: NPCNeighbour) -> VelocityObstacleRank {
        if neighbour.isDown {
            return .down
        }
        guard
            neighbour.isAIMoving,
            simd_length(neighbour.velocity) > VelocityObstacleSteering.movingSpeed
        else { return .still }
        return .moving(
            size: Int(NPCActorAvoidance.avoidRadius(of: neighbour).rounded(.down)),
            order: order(of: neighbour.key)
        )
    }

    /// The walker's own rank at the speed it wants.
    func rank(wanting speed: Float) -> VelocityObstacleRank {
        VelocityObstacleSteering.rank(
            radius: obstacleRadius, speed: speed, order: Self.order(of: actor)
        )
    }

    /// Half the larger side of the walker's box, at least 16.
    var obstacleRadius: Float {
        avoidanceHalfSize.max()
    }

    /// The most speed the walker can lose in a second; 0 without a ramp.
    var deceleration: Float {
        currentRamp.map { raceRamp.deceleration($0, run: speed(of: .run)) } ?? 0
    }

    /// The end of the present leg: the next door, or the end of the path.
    private var goalCircle: (centre: SIMD2<Float>, radius: Float)? {
        let doors = path.doorCrossings.map(\.waypointIndex).filter { $0 >= waypointIndex }
        guard
            let end = doors.min() ?? path.waypoints.indices.last,
            path.waypoints.indices.contains(end) else { return nil }
        let point = path.waypoints[end]
        return (SIMD2(point.x, point.y), doors.isEmpty ? goalRadius : Self.legEndRadius)
    }

    /// A fixed number for each actor, which orders movers of one size.
    static func order(of key: ReferenceKey) -> UInt64 {
        switch key {
        case let .plugin(_, objectID): UInt64(objectID)
        case let .generated(number): number
        }
    }
}
