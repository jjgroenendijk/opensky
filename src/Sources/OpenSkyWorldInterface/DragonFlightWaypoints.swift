// The points a flying dragon's curves pass: the circle round an orbit centre, and the
// steps of a landing path. Pure. See docs/skyrim/world/dragon-flight.md#the-flight-path and
// docs/skyrim/world/dragon-landing.md#path-to-the-approach-point.

import Foundation
import simd

nonisolated public enum DragonFlightWaypoints {
    /// The radius of a path request that was never set up.
    static func radius(_ flightRadius: Float) -> Float {
        flightRadius >= 1 ? flightRadius : DragonLandingClearance.defaultRadius
    }

    /// The orbit round `center` at `radius`, in flight order from the point the dragon
    /// starts at. `facing` is the centre's heading, counter-clockwise from +X; the points
    /// start there and go clockwise seen from above, unless the start needs a left turn.
    public static func orbit(
        from dragon: (feet: SIMD3<Float>, yaw: Float),
        around center: (point: SIMD3<Float>, facing: Float),
        radii: (orbit: Float, flight: Float), ground: (SIMD2<Float>) -> Float?
    ) -> [SIMD3<Float>] {
        let radius = radii.orbit
        let flightRadius = Self.radius(radii.flight)
        let count = max(3, Int((radius / flightRadius).rounded(.up)))
        let flatCenter = SIMD2(center.point.x, center.point.y)
        var points = (0 ..< count).map { index in
            let angle = center.facing - Float(index) * 2 * .pi / Float(count)
            let flat = flatCenter + SIMD2(cos(angle), sin(angle)) * radius
            let floor = ground(flat).map { $0 + flightRadius } ?? center.point.z
            return SIMD3(flat, max(center.point.z, floor))
        }
        let mean = points.reduce(0) { $0 + $1.z } / Float(count)
        points = points.map { SIMD3($0.x, $0.y, max($0.z, mean)) }
        let flatDragon = SIMD2(dragon.feet.x, dragon.feet.y)
        let distance = { (point: SIMD3<Float>) in
            simd_distance(SIMD2(point.x, point.y), flatDragon)
        }
        let far = points.indices.filter { distance(points[$0]) > 3 * flightRadius }
        let choices = far.isEmpty ? Array(points.indices) : far
        let turn = { (index: Int) -> Float in
            let offset = SIMD2(points[index].x, points[index].y) - flatDragon
            return remainder(atan2(offset.y, offset.x) - dragon.yaw, 2 * .pi)
        }
        var start: Int
        var reversed = false
        if simd_distance(flatDragon, flatCenter) > radius + 2 * flightRadius {
            start = choices.min { distance(points[$0]) < distance(points[$1]) } ?? 0
        } else {
            start = choices.min { abs(turn($0)) < abs(turn($1)) } ?? 0
            // A left turn to the start flies the circle the other way round.
            reversed = turn(start) > 0
        }
        return (0 ..< count).map { step in
            let index = reversed ? start - step : start + step
            return points[((index % count) + count) % count]
        }
    }
}
