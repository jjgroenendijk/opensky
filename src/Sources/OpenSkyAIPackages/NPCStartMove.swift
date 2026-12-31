// The start-moving animation a walker plays instead of a turn in place, when one of its
// Path Start idles fits the path (docs/skyrim/ai/static-pathing-patrols.md#start-moving-animation).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// One passing idle of the Path Start action, with its clips' root travel in the walker's
/// frame: +Y forward, +X right, already scaled.
nonisolated public struct NPCStartMoveClip: Equatable, Sendable {
    public let event: String
    public let travel: SIMD2<Float>
    /// The heading change over the clip, counter-clockwise positive.
    public let turn: Float
    /// The root's flat speed at the clip's end, in units per second.
    public let endSpeed: Float
    public let seconds: Float

    public init(
        event: String, travel: SIMD2<Float>, turn: Float, endSpeed: Float, seconds: Float
    ) {
        self.event = event
        self.travel = travel
        self.turn = turn
        self.endSpeed = endSpeed
        self.seconds = seconds
    }
}

/// How far the clip set of the chosen idle is.
nonisolated public enum NPCStartMoveSet: Sendable {
    case missing
    case loading
    case ready
}

/// What the mover asks of the actor's idles and graph.
public struct NPCStartMoveHooks {
    /// The candidates of an actor at the highest process level, with its pathing values
    /// filled in for the conditions; nil while their clips load.
    public var clips: (ReferenceKey, ReferenceMotionFacts) -> [NPCStartMoveClip]?
    /// Asks for the clip set of the chosen idle and tells how far it is.
    public var prepare: (ReferenceKey, String) -> NPCStartMoveSet
    /// Lets that set go.
    public var release: (ReferenceKey) -> Void
    /// Sends the chosen idle's event; false when the graph does not take it.
    public var play: (ReferenceKey, String) -> Bool

    public init(
        clips: @escaping (ReferenceKey, ReferenceMotionFacts) -> [NPCStartMoveClip]?,
        prepare: @escaping (ReferenceKey, String) -> NPCStartMoveSet = { _, _ in .ready },
        release: @escaping (ReferenceKey) -> Void = { _ in },
        play: @escaping (ReferenceKey, String) -> Bool
    ) {
        self.clips = clips
        self.prepare = prepare
        self.release = release
        self.play = play
    }
}

/// Where the walker stands when it may start moving: its yaw counter-clockwise from +X, as
/// the mover keeps it.
nonisolated struct NPCStartMoveWalker: Equatable, Sendable {
    var position: SIMD2<Float>
    var yaw: Float
    var deceleration: Float
    var goalSpeed: Float
}

nonisolated enum NPCStartMoveChoice {
    static let endSpeedShare: Float = 0.8
    static let minimumDeceleration: Float = 5
    static let reachFactor: Float = 2

    /// The closest point of the path to a clip's end, and how far along the path it lies.
    struct PathPoint: Equatable {
        let point: SIMD2<Float>
        let along: Float
    }

    /// The clip with the lowest score among those that fit, or nil when none fits or the
    /// best one travels farther than the path is long.
    static func choose(
        _ clips: [NPCStartMoveClip], walker: NPCStartMoveWalker, path: [SIMD2<Float>]
    ) -> NPCStartMoveClip? {
        let points = [walker.position] + path
        let left = length(of: points)
        var best: (clip: NPCStartMoveClip, score: Float)?
        for clip in clips {
            let end = endPoint(of: clip, walker: walker)
            guard
                let closest = closestPoint(to: end, on: points),
                fits(clip, walker: walker, closest: closest, pathLeft: left)
            else { continue }
            let score = simd_distance_squared(end, closest.point)
            if best.map({ score < $0.score }) ?? true {
                best = (clip, score)
            }
        }
        guard let best, simd_length(best.clip.travel) <= left else { return nil }
        return best.clip
    }

    static func endPoint(of clip: NPCStartMoveClip, walker: NPCStartMoveWalker) -> SIMD2<Float> {
        let forward = SIMD2(cos(walker.yaw), sin(walker.yaw))
        let right = SIMD2(sin(walker.yaw), -cos(walker.yaw))
        return walker.position + forward * clip.travel.y + right * clip.travel.x
    }

    static func fits(
        _ clip: NPCStartMoveClip, walker: NPCStartMoveWalker, closest: PathPoint, pathLeft: Float
    ) -> Bool {
        let toPoint = closest.point - walker.position
        let forward = SIMD2(cos(walker.yaw), sin(walker.yaw))
        let signedTurn = atan2(
            forward.x * toPoint.y - forward.y * toPoint.x, simd_dot(forward, toPoint)
        )
        guard (signedTurn < 0) == (clip.turn < 0) else { return false }
        let travel = simd_length(clip.travel)
        if walker.deceleration >= minimumDeceleration {
            let room = pathLeft - travel
            let endSpeed = endSpeedShare * abs(clip.endSpeed)
            let stopping = 2 * walker.deceleration * room + walker.goalSpeed * walker.goalSpeed
            guard endSpeed * endSpeed < stopping else { return false }
        }
        return closest.along < reachFactor * travel
    }

    static func length(of points: [SIMD2<Float>]) -> Float {
        zip(points, points.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
    }

    static func closestPoint(to target: SIMD2<Float>, on points: [SIMD2<Float>]) -> PathPoint? {
        guard let first = points.first else { return nil }
        var best = PathPoint(point: first, along: 0)
        var bestDistance = simd_distance_squared(target, first)
        var walked: Float = 0
        for (start, end) in zip(points, points.dropFirst()) {
            let segment = end - start
            let span = simd_length_squared(segment)
            let fraction = span > 0 ? min(max(simd_dot(target - start, segment) / span, 0), 1) : 0
            let point = start + segment * fraction
            let distance = simd_distance_squared(target, point)
            if distance < bestDistance {
                bestDistance = distance
                best = PathPoint(point: point, along: walked + sqrt(span) * fraction)
            }
            walked += sqrt(span)
        }
        return best
    }
}

/// A walker's start-moving animation: waiting for the motion of the candidates, then for the
/// clip set of the chosen one, or playing for the seconds left.
nonisolated enum NPCStartMovePhase: Equatable, Sendable {
    case waiting
    case loading(NPCStartMoveClip)
    case playing(seconds: Float)
}
