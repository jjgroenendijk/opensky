// The circles that a fitted path bends round, and the tangent lines between them.
// See docs/skyrim/ai/path-fitting.md#the-circles.

import OpenSkyWorldInterface
import simd

/// A way round a circle, seen from above.
nonisolated enum FitTurn: Float, CaseIterable {
    case clockwise = -1
    case anticlockwise = 1
}

/// A place on the navmesh.
nonisolated struct FitPlace: Equatable {
    var position: SIMD3<Float>
    var triangle: NavigationTriangleID
}

nonisolated struct FitCircle: Equatable {
    enum Kind: Equatable {
        /// The start, the goal, or an extra point beside one of them: a circle of radius 0.
        case point
        /// A corner of the corridor, passed on one side only.
        case corner(FitTurn)
        /// Beside a start or a goal at an open edge.
        case wall
        case hard
        case soft
    }

    var kind: Kind
    var center: SIMD3<Float>
    var radius: Float

    var flat: SIMD2<Float> {
        SIMD2(center.x, center.y)
    }

    var turns: [FitTurn] {
        switch kind {
        case .point: [.anticlockwise]
        case let .corner(turn): [turn]
        case .wall, .hard, .soft: FitTurn.allCases
        }
    }

    /// A line can meet it: only zones and stuck spots are in the way.
    var isObstacle: Bool {
        kind == .hard || kind == .soft
    }

    func holds(_ point: SIMD3<Float>) -> Bool {
        simd_distance(SIMD2(point.x, point.y), flat) < radius
    }

    /// The point of the edge in the direction of `point`, and in that of `other` when `point`
    /// is the centre.
    func edgePoint(toward point: SIMD3<Float>, else other: SIMD3<Float>) -> SIMD3<Float> {
        var way = point - center
        if simd_length(SIMD2(way.x, way.y)) < FitRules.centreReach {
            way = other - center
        }
        let length = simd_length(SIMD2(way.x, way.y))
        guard length > 0 else { return center + SIMD3(radius, 0, 0) }
        return center + way * (radius / length)
    }

    /// The angle from `first` to `second` along the edge in the direction `turn`, in 0 ..< 2π.
    func angle(from first: SIMD2<Float>, to second: SIMD2<Float>, turn: FitTurn) -> Float {
        guard radius > 0 else { return 0 }
        let start = first - flat
        let end = second - flat
        let swept = turn.rawValue * (atan2(end.y, end.x) - atan2(start.y, start.x))
        let angle = swept - 2 * .pi * (swept / (2 * .pi)).rounded(.down)
        // A turn of nothing must not become a whole one by rounding.
        return angle > 2 * .pi - FitRules.angleSlack ? 0 : angle
    }

    /// The point `angle` further along the edge than `first`, `offset` outside it.
    func point(
        _ angle: Float, after first: SIMD2<Float>, turn: FitTurn, offset: Float = 0
    ) -> SIMD2<Float> {
        guard radius > 0 else { return flat }
        let start = first - flat
        let turned = atan2(start.y, start.x) + turn.rawValue * angle
        return flat + SIMD2(cos(turned), sin(turned)) * (radius + offset)
    }
}

nonisolated enum FitRules {
    /// Added to the walker's path radius round every obstacle.
    static let clearance: Float = 5
    /// Nearer to a centre than this, a point has no direction of its own.
    static let centreReach: Float = 0.1
    static let angleSlack: Float = 1e-3
    /// How far a point may miss the edge of a circle and still lie on it.
    static let edgeSlack: Float = 0.05
    /// The heights of an end of a line or an arc and of its circle differ less than this.
    static let heightReach: Float = 180
}

/// The straight line that leaves one circle and arrives at another, both along their edges.
nonisolated struct FitTangent: Equatable {
    let exit: SIMD2<Float>
    let entry: SIMD2<Float>

    /// Nil when one circle holds the other, or when they overlap and the direction changes.
    init?(
        from first: FitCircle,
        _ firstTurn: FitTurn,
        to second: FitCircle,
        _ secondTurn: FitTurn
    ) {
        let between = second.flat - first.flat
        let across = secondTurn.rawValue * second.radius - firstTurn.rawValue * first.radius
        let square = simd_length_squared(between) - across * across
        let slack = FitRules.edgeSlack * (abs(across) + 1)
        guard simd_length_squared(between) > 0, square > -slack else { return nil }
        let length = max(square, 0).squareRoot()
        // `between` is `length` along the line and `across` to its left.
        let along = SIMD2(
            between.x * length + between.y * across, between.y * length - between.x * across
        ) / (length * length + across * across)
        let left = SIMD2(-along.y, along.x)
        exit = first.flat - left * (firstTurn.rawValue * first.radius)
        entry = second.flat - left * (secondTurn.rawValue * second.radius)
    }
}

/// What crossing a circle costs on top of the length of the line
/// (docs/skyrim/ai/path-fitting.md#the-extra-cost-of-a-crossing).
nonisolated struct FitCrossing {
    /// Above this length both ways round count as real ways.
    private static let shortWay: Float = 10
    private static let leastWay: Float = 1
    /// A line of a smaller flat length² meets no circle.
    private static let leastSquare: Float = 0.1

    var start: SIMD3<Float>
    var end: SIMD3<Float>
    /// The circles at the two ends of the line.
    var startCircle: FitCircle
    var endCircle: FitCircle
    /// The line runs from the start of the path to a hard circle.
    var isFirstToHard = false

    /// The line comes closer to the centre than the radius, in 3D.
    func meets(_ circle: FitCircle) -> Bool {
        let line = end - start
        guard simd_length_squared(SIMD2(line.x, line.y)) >= Self.leastSquare else { return false }
        let along = simd_clamp(
            simd_dot(circle.center - start, line) / simd_length_squared(line), 0, 1
        )
        return simd_distance(start + line * along, circle.center) < circle.radius
    }

    func extraCost(of circle: FitCircle) -> Float {
        let line = end - start
        let (first, last) = shares(in: circle)
        let ends = [
            (point: start, isInside: first <= 0, own: startCircle),
            (point: end, isInside: last >= 1, own: endCircle)
        ]
        let places = zip(ends, [first, last]).map { end, share in
            end.isInside ? edgePoint(of: circle, toward: end.point) : start + line * share
        }
        let ahead = circle.angle(
            from: SIMD2(places[0].x, places[0].y), to: SIMD2(places[1].x, places[1].y),
            turn: .anticlockwise
        ) * circle.radius
        let behind = 2 * .pi * circle.radius - ahead
        var way = min(ahead, behind)
        if way > Self.shortWay, !isFirstToHard {
            way = max(ahead, behind)
        }
        way = max(way, Self.leastWay)
        let inHard = ends.map { end in
            end.own.kind == .hard
                && simd_distance(end.own.center, circle.center) < circle.radius
        }
        way *= [1, 0.5, 0][inHard.count { $0 }]
        for (index, end) in ends.enumerated() where end.isInside && !inHard[index] {
            way += simd_distance(end.point, places[index])
        }
        let inside = simd_length(line) * (min(last, 1) - max(first, 0))
        return max(way - inside, 0)
    }

    private func edgePoint(of circle: FitCircle, toward point: SIMD3<Float>) -> SIMD3<Float> {
        let way = SIMD2(point.x, point.y) - circle.flat
        let length = simd_length(way)
        let direction = length < FitRules.centreReach ? SIMD2(1, 0) : way / length
        return circle.center + SIMD3(direction * circle.radius, 0)
    }

    /// Where the line enters and leaves the circle, seen from above, as shares of its length.
    private func shares(in circle: FitCircle) -> (first: Float, last: Float) {
        let from = SIMD2(start.x, start.y) - circle.flat
        let line = SIMD2(end.x - start.x, end.y - start.y)
        let square = simd_length_squared(line)
        let middle = -simd_dot(from, line) / square
        let miss = simd_length_squared(from + line * middle)
        let half = (max(circle.radius * circle.radius - miss, 0) / square).squareRoot()
        return (middle - half, middle + half)
    }
}
