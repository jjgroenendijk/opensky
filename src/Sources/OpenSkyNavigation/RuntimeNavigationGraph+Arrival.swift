// The navmesh point of an actor that comes into the loaded area
// (docs/skyrim/actors/unloaded-actors.md#arriving-in-the-loaded-area).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated extension RuntimeNavigationGraph {
    /// How many random points one triangle gets.
    private static let pointsPerTriangle = 40
    /// How far an actor moves to stand clear of the others.
    private static let clearingReach: Float = 512

    /// Nil off the navmesh, and where the actor cannot stand clear of the others.
    public func arrivalPoint(_ query: NavigationArrivalQuery) -> SIMD3<Float>? {
        guard let start = arrivalStart(query) else { return nil }
        let query = query.keepingBlockers(near: start.position)
        guard !query.isClear(start.position) else { return start.position }
        return clearPoint(near: start, query: query)
    }

    private func arrivalStart(_ query: NavigationArrivalQuery) -> NavigationProjection? {
        guard let spread = query.spread else { return nearest(to: query.point) }
        guard let center = nearest(to: spread.center) else { return nil }
        var random = SplitMix64(seed: query.seed)
        guard !spread.startsGame else {
            return gameStart(spread, from: center.triangle, using: &random)
        }
        let triangles = trianglesOutward(from: center.triangle) { triangle in
            Self.flatDistance(of: triangle, to: spread.center) <= spread.radius
        }
        for onlyPreferred in spread.triesPreferred ? [true, false] : [false] {
            for id in triangles {
                guard
                    let triangle = triangle(id),
                    !onlyPreferred || triangle.flags.contains(.preferred)
                else { continue }
                for _ in 0 ..< Self.pointsPerTriangle {
                    let point = Self.randomPoint(on: triangle, using: &random)
                    if spread.takes(point) {
                        return NavigationProjection(triangle: id, position: point, distance: 0)
                    }
                }
            }
        }
        return center
    }

    /// A random point on the first triangle whose middle is far enough from the centre.
    private func gameStart(
        _ spread: NavigationSpread, from start: NavigationTriangleID,
        using random: inout SplitMix64
    ) -> NavigationProjection? {
        let least = spread.startDistance(using: &random)
        var order = random
        let triangles = trianglesOutward(from: start, shuffledBy: &order) { triangle in
            Self.flatDistance(of: triangle, to: spread.center) <= spread.radius
        }
        for id in triangles {
            guard let triangle = triangle(id) else { continue }
            let middle = triangle.centroid - spread.center
            if simd_length(SIMD2(middle.x, middle.y)) >= least {
                return NavigationProjection(
                    triangle: id, position: Self.randomPoint(on: triangle, using: &random),
                    distance: 0
                )
            }
        }
        return nil
    }

    /// The first triangle, seen outward, whose nearest point or middle is clear.
    private func clearPoint(
        near start: NavigationProjection, query: NavigationArrivalQuery
    ) -> SIMD3<Float>? {
        let triangles = trianglesOutward(from: start.triangle) { triangle in
            Self.flatDistance(of: triangle, to: start.position) <= Self.clearingReach
        }
        for id in triangles {
            guard let triangle = triangle(id) else { continue }
            let points = [
                NavigationGeometry.closestPoint(on: triangle, to: start.position),
                triangle.centroid
            ]
            let clear = points.first {
                query.isClear($0) && simd_distance($0, start.position) <= Self.clearingReach
            }
            if let clear {
                return clear
            }
        }
        return nil
    }

    private func nearest(to point: SIMD3<Float>) -> NavigationProjection? {
        guard case let .hit(hit) = projection(of: point) else { return nil }
        return hit
    }

    /// The triangles joined to `start` that `reaches` takes, in the order a search meets them.
    private func trianglesOutward(
        from start: NavigationTriangleID, reaches: (RuntimeNavigationTriangle) -> Bool
    ) -> [NavigationTriangleID] {
        var order: SplitMix64?
        return trianglesOutward(from: start, order: &order, reaches: reaches)
    }

    /// The same with the neighbours of each triangle in random order.
    private func trianglesOutward(
        from start: NavigationTriangleID, shuffledBy random: inout SplitMix64,
        reaches: (RuntimeNavigationTriangle) -> Bool
    ) -> [NavigationTriangleID] {
        var order: SplitMix64? = random
        defer { random = order ?? random }
        return trianglesOutward(from: start, order: &order, reaches: reaches)
    }

    private func trianglesOutward(
        from start: NavigationTriangleID, order: inout SplitMix64?,
        reaches: (RuntimeNavigationTriangle) -> Bool
    ) -> [NavigationTriangleID] {
        var found = [start]
        var seen: Set<NavigationTriangleID> = [start]
        var next = 0
        var transitions: [NavigationTransition] = []
        while next < found.count {
            self.transitions(from: found[next], into: &transitions)
            next += 1
            if var random = order {
                transitions.shuffle(using: &random)
                order = random
            }
            for transition in transitions where !seen.contains(transition.target) {
                seen.insert(transition.target)
                if let triangle = triangle(transition.target), reaches(triangle) {
                    found.append(transition.target)
                }
            }
        }
        return found
    }

    private static func flatDistance(
        of triangle: RuntimeNavigationTriangle, to point: SIMD3<Float>
    ) -> Float {
        let nearest = NavigationGeometry.closestPoint(on: triangle, to: point)
        return simd_distance(SIMD2(nearest.x, nearest.y), SIMD2(point.x, point.y))
    }

    /// Each point of the triangle is equally likely.
    private static func randomPoint(
        on triangle: RuntimeNavigationTriangle, using random: inout SplitMix64
    ) -> SIMD3<Float> {
        let root = random.unitFloat().squareRoot()
        let side = random.unitFloat()
        let corners = triangle.vertices
        return corners.first * (1 - root) + corners.second * (root * (1 - side))
            + corners.third * (root * side)
    }
}
