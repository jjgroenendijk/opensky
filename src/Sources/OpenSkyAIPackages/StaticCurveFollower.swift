// How a static-pathing walker steers along its curve: the closest point, searched forward
// only, a target ahead by the walker's distance from the curve, and a blend of the two
// directions (docs/skyrim/ai/static-pathing-patrols.md#following-the-curve).

import simd

nonisolated struct StaticCurveFollower: Equatable, Sendable {
    /// The curve as points placed along it, on the ground plane.
    let points: [SIMD2<Float>]
    /// The walker's radius, R in the blend weight d / (2R).
    let radius: Float
    /// The segment, from `points[segment]` to the next point, that holds the closest point.
    private(set) var segment = 0
    /// The closest point's fraction along `segment`; it never moves back.
    private(set) var along: Float = 0

    /// Below this distance from the curve the walker follows the curve's direction alone.
    static let onCurve: Float = 0.1
    /// From this distance on, the search runs over every later segment.
    static let searchAllDistance: Float = 10
    /// How far along the curve the fallback chord reaches.
    static let chordLength: Float = 10

    init(points: [SIMD2<Float>], radius: Float) {
        self.points = points
        self.radius = max(radius, 1)
    }

    struct Steer: Equatable {
        /// The unit direction to walk in, or zero at the end of the curve.
        let direction: SIMD2<Float>
        /// The walker's horizontal distance from the curve.
        let distance: Float
    }

    mutating func steer(from feet: SIMD2<Float>) -> Steer {
        guard points.count >= 2 else {
            let toEnd = (points.last ?? feet) - feet
            return Steer(direction: Self.unit(toEnd), distance: simd_length(toEnd))
        }
        var closest = Self.closest(on: segment, from: along, of: points, to: feet)
        while closest.along >= 1, segment + 2 < points.count {
            segment += 1
            closest = Self.closest(on: segment, from: 0, of: points, to: feet)
        }
        if closest.distance >= Self.searchAllDistance {
            for later in segment + 1 ..< points.count - 1 {
                let candidate = Self.closest(on: later, from: 0, of: points, to: feet)
                if candidate.distance <= closest.distance {
                    segment = later
                    closest = candidate
                }
            }
        }
        along = closest.along
        let distance = closest.distance
        let tangent = Self.unit(points[segment + 1] - points[segment])
        let last = points[points.count - 1]
        let target = point(along: distance, from: (segment, closest.along))
        guard target.beforeEnd else {
            return Steer(direction: Self.unit(last - feet), distance: distance)
        }
        guard distance > Self.onCurve else {
            return Steer(direction: tangent, distance: distance)
        }
        var curveDirection = tangent
        let toTarget = Self.unit(target.point - feet)
        if simd_length(tangent) < 0.001 || simd_dot(tangent, toTarget) < 0 {
            let chordEnd = point(along: Self.chordLength, from: (segment, closest.along))
            curveDirection = Self.unit(chordEnd.point - closest.point)
        }
        let weight = min(max(distance / (2 * radius), 0), 1)
        let blended = toTarget * weight + curveDirection * (1 - weight)
        return Steer(direction: Self.unit(blended), distance: distance)
    }

    /// The point `length` further along the curve from `start`, and whether it lies
    /// before the last point.
    private func point(
        along length: Float, from start: (segment: Int, along: Float)
    ) -> (point: SIMD2<Float>, beforeEnd: Bool) {
        var index = start.segment
        var remaining = length
        var from = simd_mix(points[index], points[index + 1], SIMD2(repeating: start.along))
        while index + 1 < points.count {
            let end = points[index + 1]
            let left = simd_distance(from, end)
            if remaining <= left {
                let fraction = left > 0 ? remaining / left : 0
                return (from + (end - from) * fraction, true)
            }
            remaining -= left
            from = end
            index += 1
        }
        return (points[points.count - 1], false)
    }

    /// A point on one segment: where it is, its fraction along the segment, and its
    /// distance from the walker.
    private struct CurvePoint {
        let point: SIMD2<Float>
        let along: Float
        let distance: Float
    }

    private static func closest(
        on segment: Int, from first: Float, of points: [SIMD2<Float>], to feet: SIMD2<Float>
    ) -> CurvePoint {
        let start = points[segment]
        let span = points[segment + 1] - start
        let lengthSquared = simd_length_squared(span)
        let along = lengthSquared > 0
            ? min(max(simd_dot(feet - start, span) / lengthSquared, first), 1) : 1
        let point = start + span * along
        return CurvePoint(point: point, along: along, distance: simd_distance(point, feet))
    }

    private static func unit(_ vector: SIMD2<Float>) -> SIMD2<Float> {
        let length = simd_length(vector)
        return length > 0 ? vector / length : .zero
    }
}
