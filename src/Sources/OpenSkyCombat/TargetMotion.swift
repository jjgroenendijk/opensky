// How the target of a fighter's shot moves while the shot is in the air.
// See docs/skyrim/combat/npc-aim.md#the-target-during-the-flight.

import Foundation
public import OpenSkyWorldInterface
import simd

nonisolated public struct TargetMotion: Equatable, Sendable {
    /// A way the target follows, which leads the shot before its velocity does.
    public enum Route: Equatable, Sendable {
        /// The points of a walk that are still ahead.
        case walk([SIMD3<Float>])
        case flight(DragonFlightPath)
    }

    /// The speed of its body, falling included, in units a second.
    public var velocity: SIMD3<Float>
    public var route: Route?
    /// How fast it follows `route`.
    public var routeSpeed: Float

    public init(
        velocity: SIMD3<Float> = .zero, route: Route? = nil, routeSpeed: Float = 0
    ) {
        self.velocity = velocity
        self.route = route
        self.routeSpeed = routeSpeed
    }

    /// A shorter movement is not looked up on the navmesh.
    static let uncheckedDistance: Float = 32

    /// Where a target that stands at `feet` is after `seconds`. `held` gives the place a
    /// straight walk over the navmesh reaches, or nil without a navmesh.
    func place(
        from feet: SIMD3<Float>, after seconds: Float,
        held: (SIMD3<Float>, SIMD3<Float>) -> SIMD3<Float>?
    ) -> SIMD3<Float> {
        switch route {
        case let .walk(points):
            return Self.point(along: [feet] + points, at: routeSpeed * seconds)
        case let .flight(path):
            return path.point(at: path.travelled + routeSpeed * seconds)
        case nil:
            let goal = feet + velocity * seconds
            guard simd_distance(feet, goal) > Self.uncheckedDistance else { return goal }
            return held(feet, goal) ?? goal
        }
    }

    /// The direction of the walk at the place reached after `seconds`, as a yaw.
    func pathYaw(from feet: SIMD3<Float>, after seconds: Float) -> Float? {
        guard case let .walk(points) = route else { return nil }
        var left = routeSpeed * seconds
        var yaw: Float?
        for (start, end) in zip([feet] + points, points) where start != end {
            yaw = atan2(end.y - start.y, end.x - start.x)
            left -= simd_distance(start, end)
            if left < 0 {
                break
            }
        }
        return yaw
    }

    /// The point `distance` along `points`, held at the last one.
    private static func point(along points: [SIMD3<Float>], at distance: Float) -> SIMD3<Float> {
        var left = distance
        for (start, end) in zip(points, points.dropFirst()) {
            let length = simd_distance(start, end)
            guard left > length else {
                return length > 0 ? start + (end - start) * (left / length) : start
            }
            left -= length
        }
        return points.last ?? .zero
    }
}
