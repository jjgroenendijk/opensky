// Steers the player along a list of points with the same turn and forward input a
// person gives (docs/opensky/tools/game-commands.md#walking).

import Foundation
import simd

/// Where `input walk` goes: a placed reference or a point.
nonisolated public enum AgentWalkTarget: Equatable, Sendable {
    case reference(String)
    case point(SIMD3<Float>)
}

/// The route the game planned for a walk.
nonisolated public struct AgentWalkRoute: Equatable, Sendable {
    /// The points to pass, the goal last.
    public var waypoints: [SIMD3<Float>]
    /// False when the navmesh gave no path and the route is a straight line.
    public var onNavmesh: Bool

    public init(waypoints: [SIMD3<Float>], onNavmesh: Bool) {
        self.waypoints = waypoints
        self.onNavmesh = onNavmesh
    }
}

/// The player's feet and the camera's yaw, in degrees: 0 looks along +X, and the
/// yaw grows when the view turns left.
nonisolated public struct AgentWalkerPose: Equatable, Sendable {
    public var feet: SIMD3<Float>
    public var yawDegrees: Float

    public init(feet: SIMD3<Float>, yawDegrees: Float) {
        self.feet = feet
        self.yawDegrees = yawDegrees
    }
}

nonisolated public struct AgentWalkSteering: Equatable, Sendable {
    /// A point closer than this counts as passed. About a stride, so the walker does
    /// not circle a point that sits on a stair edge.
    public static let waypointReach: Float = 48
    /// Forward is held only while the goal is this close to straight ahead; past it
    /// the walker turns on the spot first.
    public static let forwardConeDegrees: Float = 60
    /// The goal may be this far above or below the feet and still count as reached.
    public static let arriveHeight: Float = 128
    /// The walker must get this much closer to its point within `stuckSeconds`.
    public static let progressStep: Float = 16
    public static let stuckSeconds = 3.0

    public enum Order: Equatable, Sendable {
        /// Turn right by this many degrees and hold forward or not.
        case steer(turnDegrees: Float, forward: Bool)
        case arrived
        /// No progress for `stuckSeconds`.
        case stuck
    }

    public private(set) var route: AgentWalkRoute
    public private(set) var next = 0
    public let arriveRadius: Float
    private var bestDistance = Float.infinity
    private var lastProgress: Double?

    public init(route: AgentWalkRoute, arriveRadius: Float) {
        self.route = route
        self.arriveRadius = arriveRadius
    }

    /// Starts over on a new route, as after a repath.
    public mutating func replan(_ newRoute: AgentWalkRoute) {
        route = newRoute
        next = 0
        bestDistance = .infinity
        lastProgress = nil
    }

    public mutating func order(pose: AgentWalkerPose, now: Double) -> Order {
        let points = route.waypoints
        guard let goal = points.last else { return .arrived }
        if
            horizontalDistance(pose.feet, goal) <= arriveRadius,
            abs(goal.z - pose.feet.z) <= Self.arriveHeight
        {
            return .arrived
        }
        while
            next < points.count - 1,
            horizontalDistance(pose.feet, points[next]) <= Self.waypointReach
        {
            next += 1
            bestDistance = .infinity
        }
        let aim = points[next]
        let distance = horizontalDistance(pose.feet, aim)
        if distance < bestDistance - Self.progressStep || lastProgress == nil {
            bestDistance = distance
            lastProgress = now
        } else if let lastProgress, now - lastProgress > Self.stuckSeconds {
            return .stuck
        }
        let offset = SIMD2(aim.x - pose.feet.x, aim.y - pose.feet.y)
        let bearing = atan2(offset.y, offset.x) * 180 / .pi
        let turn = Self.wrappedDegrees(pose.yawDegrees - bearing)
        return .steer(turnDegrees: turn, forward: abs(turn) <= Self.forwardConeDegrees)
    }

    /// An angle in (-180, 180].
    static func wrappedDegrees(_ degrees: Float) -> Float {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value <= -180 { value += 360 }
        if value > 180 { value -= 360 }
        return value
    }

    private func horizontalDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        simd_length(SIMD2(a.x - b.x, a.y - b.y))
    }
}
