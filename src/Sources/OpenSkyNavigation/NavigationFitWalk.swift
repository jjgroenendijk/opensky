// The walks over the navmesh that decide whether a line or an arc of a fitted path is free.
// See docs/skyrim/ai/path-fitting.md#the-navmesh-tests.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated struct FitWalk {
    /// The share of the side reach at which the two side lines run.
    private static let sideShare: Float = 0.9
    /// A side line is this share shorter at the start and at the goal of the path.
    private static let pullShare: Float = 0.45
    private static let arcStep: Float = .pi / 12
    /// An inner arc of a smaller radius is a point.
    private static let leastInner: Float = 1
    private static let preferredShare: Float = 0.5
    private static let sideDivisor: Float = 1.01

    let graph: RuntimeNavigationGraph
    let query: NavigationPathQuery
    /// A section that starts in water has no height tests.
    var isWater = false

    /// The walker's path radius with the clearance.
    var clearRadius: Float {
        query.capsuleRadius + FitRules.clearance
    }

    /// How far to each side of the path the navmesh must be free.
    var sideReach: Float {
        clearRadius / Self.sideDivisor
    }

    // MARK: Lines

    /// The walk from `place` straight to `end`; nil when something stops it.
    func line(
        from place: FitPlace, to end: SIMD2<Float>
    ) -> (place: FitPlace, walk: NavigationLineWalk)? {
        let isLarge = query.largeActor
            || query.capsuleRadius >= NavigationStraightLine.largeRadius
        let target = SIMD3(end, place.position.z)
        guard
            let walk = graph.line(from: place.position, on: place.triangle, to: target, crosses: {
                !(isLarge && $0.into.flags.contains(.noLargeCreatures))
                    && query.water.enters(water: $0.into.flags.contains(.water))
            }),
            let node = walk.corridor.last, let triangle = graph.triangle(node)
        else { return nil }
        let height = NavigationGeometry.closestPoint(on: triangle, to: target).z
        return (FitPlace(position: SIMD3(end, height), triangle: node), walk)
    }

    /// The length of a walked line; a stretch over preferred triangles counts half.
    func cost(from start: SIMD3<Float>, _ walked: (place: FitPlace, walk: NavigationLineWalk))
        -> Float
    {
        let length = simd_distance(start, walked.place.position)
        guard graph.hasPreferredTriangles else { return length }
        let points = [start] + walked.walk.crossings + [walked.place.position]
        let preferred = zip(walked.walk.corridor, zip(points, points.dropFirst()))
            .filter { graph.triangle($0.0)?.flags.contains(.preferred) == true }
            .reduce(Float(0)) { $0 + simd_distance($1.1.0, $1.1.1) }
        return max(length - preferred * (1 - Self.preferredShare), 0)
    }

    /// The two lines beside the one from `start` to `end`. `pulled` tells which ends are the
    /// path's own, and `skipped` a circle whose side is not tested.
    func sidesAreFree(
        from start: FitPlace, to end: SIMD2<Float>, pulled: (start: Bool, end: Bool),
        skipped: FitCircle?
    ) -> Bool {
        let from = SIMD2(start.position.x, start.position.y)
        let length = simd_distance(from, end)
        guard length > NavigationGeometry.epsilon else { return true }
        let along = (end - from) / length
        let left = SIMD2(-along.y, along.x)
        let pull = along * min(sideReach, length) * Self.pullShare
        return [Float(1), -1].allSatisfy { side in
            if let skipped, simd_dot(skipped.flat - from, left) * side > 0 {
                return true
            }
            let offset = left * (side * Self.sideShare * sideReach)
            guard
                let first = line(from: start, to: from + offset + (pulled.start ? pull : .zero))
            else { return false }
            return line(from: first.place, to: end + offset - (pulled.end ? pull : .zero)) != nil
        }
    }

    // MARK: Arcs

    /// The places on the way `angle` round `circle` from `start`, `offset` outside its edge.
    /// The last one is the end; nil when something stops the walk.
    func arc(
        _ angle: Float, round circle: FitCircle, _ turn: FitTurn, from start: FitPlace,
        offset: Float = 0
    ) -> FitPlace? {
        let first = SIMD2(start.position.x, start.position.y)
        if circle.radius + offset < Self.leastInner {
            return line(from: start, to: circle.flat)?.place
        }
        var here = start
        if offset != 0 {
            guard
                let moved = line(
                    from: start, to: circle.point(0, after: first, turn: turn, offset: offset)
                )
            else { return nil }
            here = moved.place
        }
        var walked: Float = 0
        while walked < angle {
            walked = min(walked + Self.arcStep, angle)
            let next = circle.point(walked, after: first, turn: turn, offset: offset)
            guard let step = line(from: here, to: next) else { return nil }
            here = step.place
        }
        return here
    }

    /// The height of `place` fits the circle it belongs to.
    func hasGoodHeight(_ place: FitPlace, at circle: FitCircle) -> Bool {
        isWater || abs(place.position.z - circle.center.z) < FitRules.heightReach
    }
}
