// The points a flying dragon passes on a circle round an orbit centre. Pure.
// See docs/skyrim/world/dragon-flight.md#the-flight-path.

import Foundation
import simd

nonisolated public enum DragonFlightWaypoints {
    /// The radius of a path request that was never set up.
    static func radius(_ flightRadius: Float) -> Float {
        flightRadius >= 1 ? flightRadius : DragonLandingClearance.defaultRadius
    }

    /// Every second point of the circle round `center`, in flight order. The angles count
    /// from the dragon's heading and go clockwise seen from above, unless the first point
    /// needs a left turn.
    public static func orbit(
        from dragon: (feet: SIMD3<Float>, yaw: Float),
        around center: SIMD3<Float>,
        radii: (orbit: Float, flight: Float), ground: (SIMD2<Float>) -> Float?
    ) -> [SIMD3<Float>] {
        let radius = radii.orbit
        let flightRadius = Self.radius(radii.flight)
        let count = max(3, Int((radius / flightRadius).rounded(.up)))
        let flatCenter = SIMD2(center.x, center.y)
        let circle = (0 ..< count).map { index in
            let angle = dragon.yaw - Float(index) * 2 * .pi / Float(count)
            let flat = flatCenter + SIMD2(cos(angle), sin(angle)) * radius
            let floor = ground(flat).map { $0 + flightRadius } ?? center.z
            return SIMD3(flat, max(center.z, floor))
        }
        let mean = circle.reduce(0) { $0 + $1.z } / Float(count)
        let points = stride(from: 0, to: count, by: 2).map { index in
            SIMD3(circle[index].x, circle[index].y, max(circle[index].z, mean))
        }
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
        let isFar = simd_distance(flatDragon, flatCenter) > radius + 2 * flightRadius
        let start = choices.min {
            isFar ? distance(points[$0]) < distance(points[$1]) : abs(turn($0)) < abs(turn($1))
        } ?? 0
        // A left turn to the first point flies the circle the other way round.
        let step = turn(start) > 0 ? points.count - 1 : 1
        return points.indices.map { points[(start + $0 * step) % points.count] }
    }
}
