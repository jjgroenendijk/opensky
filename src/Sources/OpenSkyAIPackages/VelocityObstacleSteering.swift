// A walker's velocity-obstacle steering: the first of a few fixed headings that hits no
// moving actor within a second, else a stop. See docs/skyrim/ai/velocity-obstacles.md.

import simd

/// Who gives way: a walker avoids only obstacles that rank above it.
nonisolated enum VelocityObstacleRank: Comparable, Sendable {
    /// Dead and dying actors, which nobody avoids.
    case down
    /// An actor its AI moves faster than `VelocityObstacleSteering.movingSpeed`: a smaller
    /// one avoids a larger one, and equal sizes go by `order`.
    case moving(size: Int, order: UInt64)
    /// Standing actors and actors no AI moves, which every moving walker avoids.
    case still
}

/// Another actor as the steering sees it, flat on the ground plane.
nonisolated struct VelocityObstacle: Equatable, Sendable {
    var position: SIMD2<Float>
    var velocity: SIMD2<Float>
    var radius: Float
    var rank: VelocityObstacleRank

    var speed: Float {
        simd_length(velocity)
    }
}

/// The walker's side of one steering step.
nonisolated struct VelocityObstacleWalker: Sendable {
    var position: SIMD2<Float>
    var radius: Float
    /// The unit direction the path wants this frame.
    var heading: SIMD2<Float>
    /// The unit direction of the path at the point nearest to the walker.
    var pathDirection: SIMD2<Float>
    var speed: Float
    /// The forward walk speed of the walker's movement type.
    var forwardWalkSpeed: Float
    /// Seconds the walker needs to stop from the speed it wants.
    var stoppingSeconds: Float
    /// The end of the present leg, and how near counts as there.
    var goal: (centre: SIMD2<Float>, radius: Float)?
}

nonisolated enum VelocityObstacleSteering {
    /// Moving actors are judged over this many seconds.
    static let collisionSeconds: Float = 1
    /// The navmesh edges are judged over the walker's stopping time, kept in this range.
    static let edgeSeconds: ClosedRange<Float> = 0.25 ... 1
    /// The speed fraction of the slow candidate.
    static let slowDown: Float = 0.5
    /// Slower than this, in units a second, an actor counts as standing.
    static let movingSpeed: Float = 5
    /// The turns tried after the path direction, in order.
    static let turns: [Float] = [0, .pi / 4, .pi / 2, -.pi / 4, -.pi / 2]

    enum Decision: Equatable {
        /// The wanted velocity is clear.
        case keep
        /// Move along `direction`, a unit vector, at `speed`.
        case steer(direction: SIMD2<Float>, speed: Float)
        /// No candidate is clear: stand and wait.
        case wait
    }

    /// The walker's own rank, from the speed it wants.
    static func rank(radius: Float, speed: Float, order: UInt64) -> VelocityObstacleRank {
        speed > movingSpeed ? .moving(size: Int(radius.rounded(.down)), order: order) : .still
    }

    static func decide(
        _ walker: VelocityObstacleWalker, rank: VelocityObstacleRank,
        obstacles: [VelocityObstacle], edges: () -> [[SIMD2<Float>]]
    ) -> Decision {
        let avoided = obstacles.filter { rank < $0.rank }
        if holdsGoal(walker, obstacles: avoided) {
            return .wait
        }
        let wanted = walker.heading * walker.speed
        guard avoided.contains(where: { hits(walker, velocity: wanted, obstacle: $0) }) else {
            return .keep
        }
        let moving = avoided.filter { $0.speed > movingSpeed }
        let horizon = min(
            max(walker.stoppingSeconds, edgeSeconds.lowerBound), edgeSeconds.upperBound
        )
        let chains = edges()
        for turn in turns {
            let direction = rotated(walker.pathDirection, by: turn)
            let velocity = direction * walker.speed
            let clear = !moving.contains { hits(walker, velocity: velocity, obstacle: $0) }
                && !VelocityObstacleEdges.block(
                    chains, from: walker.position, velocity: velocity, seconds: horizon
                )
            if clear {
                return .steer(direction: direction, speed: walker.speed)
            }
        }
        if walker.forwardWalkSpeed < walker.speed * slowDown {
            let velocity = walker.heading * walker.speed * slowDown
            if !moving.contains(where: { hits(walker, velocity: velocity, obstacle: $0) }) {
                return .steer(direction: walker.heading, speed: walker.speed * slowDown)
            }
        }
        return .wait
    }

    /// True when `velocity` brings the walker into the obstacle within `collisionSeconds`.
    /// Already touching, it hits when the two velocities summed point at the obstacle, as
    /// the game tests it.
    static func hits(
        _ walker: VelocityObstacleWalker, velocity: SIMD2<Float>, obstacle: VelocityObstacle
    ) -> Bool {
        let offset = obstacle.position - walker.position
        let reach = walker.radius + obstacle.radius
        if simd_length_squared(offset) <= reach * reach {
            return simd_dot(velocity + obstacle.velocity, offset) > 0
        }
        let closing = velocity - obstacle.velocity
        guard let seconds = timeToReach(offset: offset, closing: closing, reach: reach) else {
            return false
        }
        return seconds < collisionSeconds
    }

    /// The first time the gap `offset`, closing at `closing`, shrinks to `reach`.
    static func timeToReach(offset: SIMD2<Float>, closing: SIMD2<Float>, reach: Float) -> Float? {
        let a = simd_length_squared(closing)
        guard a > 0 else { return nil }
        let b = simd_dot(offset, closing)
        guard b > 0 else { return nil }
        let excess = simd_length_squared(offset) - reach * reach
        let discriminant = b * b - a * excess
        guard discriminant >= 0 else { return nil }
        return (b - discriminant.squareRoot()) / a
    }

    /// The goal is taken: an obstacle nearer to it than the walker covers it whole, and the
    /// walker would reach it within `collisionSeconds`.
    static func holdsGoal(_ walker: VelocityObstacleWalker, obstacles: [VelocityObstacle]) -> Bool {
        guard let goal = walker.goal, walker.speed > 0 else { return false }
        let walkerDistance = simd_distance(walker.position, goal.centre)
        guard walkerDistance / walker.speed < collisionSeconds else { return false }
        return obstacles.contains { obstacle in
            let distance = simd_distance(obstacle.position, goal.centre)
            return distance + goal.radius <= walker.radius + obstacle.radius
                && distance < walkerDistance
        }
    }

    static func rotated(_ vector: SIMD2<Float>, by angle: Float) -> SIMD2<Float> {
        let (sine, cosine) = (sinf(angle), cosf(angle))
        return SIMD2(vector.x * cosine - vector.y * sine, vector.x * sine + vector.y * cosine)
    }
}
