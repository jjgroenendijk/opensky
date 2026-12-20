// A walker of a race with flags 2 `0x1` steers round moving actors by velocity obstacles,
// and stands to wait when no heading is clear. See docs/skyrim/ai/velocity-obstacles.md.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// The watched obstacles are at least this wide, as the game sizes them from the bound.
    static let minimumObstacleRadius: Float = 16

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
        let walker = VelocityObstacleWalker(
            position: flat, radius: capsule.radius, heading: simd_normalize(direction),
            speed: speed, forwardWalkSpeed: self.speed(of: .walk), stoppingSeconds: nil,
            goal: waypointIndex == path.waypoints.count - 1
                ? (SIMD2(waypoint.x, waypoint.y), Self.waypointTolerance) : nil
        )
        let decision = VelocityObstacleSteering.decide(
            walker,
            rank: VelocityObstacleSteering.rank(
                radius: capsule.radius, speed: speed, order: Self.order(of: actor)
            ),
            obstacles: watchedObstacles(from: flat, currentSpeed: current, world: world),
            edges: { world.openEdges(feet, capsule.radius + speed) }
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
        let remaining = SIMD2(waypoint.x, waypoint.y) - flat
        guard simd_length(remaining) > 0 else { return false }
        let speed = speed(of: .walk)
        let walker = VelocityObstacleWalker(
            position: flat, radius: capsule.radius, heading: simd_normalize(remaining),
            speed: speed, forwardWalkSpeed: speed, stoppingSeconds: nil, goal: nil
        )
        let rank = VelocityObstacleSteering.rank(
            radius: capsule.radius, speed: speed, order: Self.order(of: actor)
        )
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
            let steeredHeading, movementSpeeds.speeds?.movesSideways == false
        else { return pathYaw }
        return NPCYawMath.turn(
            from: yaw, to: atan2f(steeredHeading.y, steeredHeading.x),
            maximum: movingTurnRate(gait: gait) * max(frameTime, 0)
        )
    }

    /// The nearest actors within the watch range, at most `NPCActorAvoidance.maximumActors`.
    /// The player counts only while this walker detects it.
    func watchedObstacles(
        from feet: SIMD2<Float>, currentSpeed: Float, world: NPCMovementWorld
    ) -> [VelocityObstacle] {
        let range = NPCActorAvoidance.watchRange
        let watch = min(
            max(currentSpeed * NPCActorAvoidance.watchTime, range.lowerBound),
            range.upperBound
        )
            + capsule.radius / 2
        return neighbours.filter { neighbour in
            simd_distance(neighbour.position, feet) <= watch + neighbour.radius
                && (neighbour.key != .player || world.detectsPlayer(actor))
        }
        .sorted { simd_distance($0.position, feet) < simd_distance($1.position, feet) }
        .prefix(NPCActorAvoidance.maximumActors)
        .map { neighbour in
            let radius = max(neighbour.radius, Self.minimumObstacleRadius)
            let speed = simd_length(neighbour.velocity)
            let rank: VelocityObstacleRank = if neighbour.isDown {
                .down
            } else if neighbour.isAIMoving, speed > VelocityObstacleSteering.movingSpeed {
                .moving(size: Int(radius.rounded(.down)), order: Self.order(of: neighbour.key))
            } else {
                .still
            }
            return VelocityObstacle(
                position: neighbour.position, velocity: neighbour.velocity, radius: radius,
                rank: rank
            )
        }
    }

    /// A fixed number for each actor, which orders movers of one size.
    static func order(of key: ReferenceKey) -> UInt64 {
        switch key {
        case let .plugin(_, objectID): UInt64(objectID)
        case let .generated(number): number
        }
    }
}
