// The circles of one section of a corridor, and which of them the search tries from which.
// See docs/skyrim/ai/path-fitting.md#the-search-over-circles.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// A stretch of a corridor that is fitted at once.
nonisolated struct FitSection {
    let start: FitPlace
    let goal: FitPlace
    var edges: [(SIMD3<Float>, SIMD3<Float>)] = []
    /// The triangles of the stretch, in walking order.
    var triangles: [NavigationTriangleID] = []
    /// It starts and ends where the path does, so its side lines are pulled in there.
    var isFirst = true
    var isLast = true
    var isWater = false
}

nonisolated struct FitMap {
    static let start = 0
    static let goal = 1

    private(set) var circles: [FitCircle]
    /// The corners in walking order, each with its order in the corridor.
    private(set) var left: [(circle: Int, order: Int)] = []
    private(set) var right: [(circle: Int, order: Int)] = []
    /// The points and wall circles that only the start leads to, and those that lead to the goal.
    private(set) var startWays: [Int] = []
    private(set) var goalWays: [Int] = []
    private(set) var obstacles: [Int] = []
    /// The zone whose edge an exit or entry point lies on.
    private(set) var owners: [Int: Int] = [:]

    init(_ section: FitSection, walk: FitWalk) {
        circles = [section.start, section.goal].map {
            FitCircle(kind: .point, center: $0.position, radius: 0)
        }
        let first = section.triangles.first.flatMap(walk.graph.triangle)?.centroid
        let sides = FitCorridorSides(
            edges: section.edges, origin: first ?? section.start.position
        )
        for turn in FitTurn.allCases {
            let corners = sides.corners(
                turn, from: section.start.position, to: section.goal.position,
                radius: walk.clearRadius
            ).map { corner in
                (
                    circle: add(.corner(turn), at: corner.vertex, radius: walk.clearRadius),
                    order: corner.order
                )
            }
            if turn == .anticlockwise {
                left = corners
            } else {
                right = corners
            }
        }
        addObstacles(section, walk: walk)
        startWays += exitPoints(at: section.start, toward: section.goal)
        goalWays += exitPoints(at: section.goal, toward: section.start)
        startWays += wallWays(at: section.start, walk: walk)
        goalWays += wallWays(at: section.goal, walk: walk)
    }

    /// The corners a corner leads to: the later ones of its own side, then the later ones of
    /// the other side.
    func corners(after circle: Int) -> [ArraySlice<Int>] {
        for (own, other) in [(left, right), (right, left)] {
            guard let index = own.firstIndex(where: { $0.circle == circle }) else { continue }
            return [
                own[(index + 1)...].map(\.circle)[...],
                other.filter { $0.order > own[index].order }.map(\.circle)[...]
            ]
        }
        return [right.map(\.circle)[...], left.map(\.circle)[...]]
    }

    /// A line between the two leaves or enters a tight place, so no hard zone stops it.
    func ignoresHard(from first: Int, to second: Int) -> Bool {
        first == Self.start && startWays.contains(second) && circles[second].kind == .point
            || second == Self.goal && goalWays.contains(first) && circles[first].kind == .point
            || owners[first] == second || owners[second] == first
    }

    private mutating func add(
        _ kind: FitCircle.Kind, at center: SIMD3<Float>, radius: Float
    ) -> Int {
        circles.append(FitCircle(kind: kind, center: center, radius: radius))
        return circles.count - 1
    }

    private mutating func addObstacles(_ section: FitSection, walk: FitWalk) {
        for zone in walk.query.avoidZones {
            var circle = FitCircle(
                kind: zone.isHard ? .hard : .soft, center: zone.start,
                radius: zone.radius + walk.clearRadius
            )
            if circle.holds(section.goal.position) {
                circle.kind = .soft
            }
            obstacles.append(add(circle.kind, at: circle.center, radius: circle.radius))
        }
        var seen: Set<FormID> = []
        for node in section.triangles where seen.insert(node.navmesh).inserted {
            for spot in walk.graph.stuckSpots[node.navmesh] ?? [] {
                spots.insert(add(.soft, at: spot.place, radius: spot.radius + walk.clearRadius))
            }
        }
        obstacles += spots.sorted()
    }

    private var spots: Set<Int> = []

    private mutating func exitPoints(at end: FitPlace, toward other: FitPlace) -> [Int] {
        obstacles.filter { !spots.contains($0) && circles[$0].holds(end.position) }.map { zone in
            let point = circles[zone].edgePoint(toward: end.position, else: other.position)
            let index = add(.point, at: point, radius: 0)
            owners[index] = zone
            return index
        }
    }

    private mutating func wallWays(at end: FitPlace, walk: FitWalk) -> [Int] {
        guard let wall = FitWall(at: end, reach: walk.clearRadius, graph: walk.graph) else {
            return []
        }
        return wall.points.map { add(.point, at: $0, radius: 0) }
            + wall.centers.map { add(.wall, at: $0, radius: walk.clearRadius) }
    }
}

/// The open edges beside a start or a goal, and the ways from there into the open
/// (docs/skyrim/ai/path-fitting.md#a-start-or-goal-in-a-tight-place).
nonisolated struct FitWall {
    private static let pointShares: [Float] = [1.0 / 3, 2.0 / 3, 1]
    private static let circleOffset: Float = 1.01
    private static let inset: Float = 0.01
    /// The heights an edge may have above the place.
    private static let heights: Range<Float> = -64 ..< 180

    private(set) var points: [SIMD3<Float>] = []
    private(set) var centers: [SIMD3<Float>] = []

    init?(at end: FitPlace, reach: Float, graph: RuntimeNavigationGraph) {
        let place = end.position
        guard let mesh = graph.mesh(containing: end.triangle) else { return nil }
        let near = mesh.openEdges().map { ($0, $0.nearestPoint(to: place)) }.filter { _, point in
            Self.flat(point, place) <= reach && Self.heights.contains(point.z - place.z)
        }
        guard let nearest = near.min(by: { Self.flat($0.1, place) < Self.flat($1.1, place) })
        else { return nil }
        let along = simd_normalize(nearest.0.direction)
        centers = [Float(1), -1].map { side in
            let center = nearest.1
                + SIMD3(along * (side * Self.circleOffset * reach), 0)
            return center + (place - center) * Self.inset
        }
        guard let way = Self.freeWay(from: place, past: near.map(\.0), reach: reach) else { return }
        points = Self.pointShares.map { place + SIMD3(way * ($0 * reach), 0) }
    }

    private static func flat(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(first.x, first.y), SIMD2(second.x, second.y))
    }

    /// The middle of the widest angle in which no open edge lies within `reach`.
    private static func freeWay(
        from place: SIMD3<Float>, past edges: [NavigationOpenEdge], reach: Float
    ) -> SIMD2<Float>? {
        let blocked = edges.compactMap { angles(of: $0, from: place, reach: reach) }
            .sorted { $0.lowerBound < $1.lowerBound }
        guard let first = blocked.first else { return nil }
        var best: (width: Float, middle: Float) = (0, 0)
        var end = first.upperBound
        for range in blocked.dropFirst() + [
            first.lowerBound + 2 * .pi ... first.upperBound + 2 * .pi
        ] {
            let gap = range.lowerBound - end
            if gap > best.width {
                best = (gap, end + gap / 2)
            }
            end = max(end, range.upperBound)
        }
        return best.width > 0 ? SIMD2(cos(best.middle), sin(best.middle)) : nil
    }

    /// The angles at which the part of the edge within `reach` lies.
    private static func angles(
        of edge: NavigationOpenEdge, from place: SIMD3<Float>, reach: Float
    ) -> ClosedRange<Float>? {
        let origin = SIMD2(place.x, place.y)
        let from = SIMD2(edge.start.x, edge.start.y) - origin
        let line = edge.direction
        let square = simd_length_squared(line)
        guard square > 0 else { return nil }
        let middle = -simd_dot(from, line) / square
        let miss = simd_length_squared(from + line * middle)
        guard miss <= reach * reach else { return nil }
        let half = ((reach * reach - miss) / square).squareRoot()
        let first = from + line * simd_clamp(middle - half, 0, 1)
        let last = from + line * simd_clamp(middle + half, 0, 1)
        // The walkable side is on the left, so the edge runs anticlockwise round the place.
        let start = atan2(first.y, first.x)
        var width = atan2(last.y, last.x) - start
        if width < 0 {
            width += 2 * .pi
        }
        return width < .pi ? start ... start + width : start + width - 2 * .pi ... start
    }
}
