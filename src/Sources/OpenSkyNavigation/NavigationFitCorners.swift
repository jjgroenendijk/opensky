// The corners of a triangle corridor that a path bends round.
// See docs/skyrim/ai/path-fitting.md#the-corners-of-the-corridor.

import simd

/// A vertex at the side of a corridor, and its number in walking order over both sides.
nonisolated struct FitCorner: Equatable {
    let vertex: SIMD3<Float>
    let order: Int
}

nonisolated struct FitCorridorSides: Equatable {
    /// Below it, two vertices of two navmeshes are the same one.
    private static let sameVertex: Float = 1
    /// The sine of about 1.15°.
    private static let leastTurn: Float = 0.02

    private(set) var left: [FitCorner] = []
    private(set) var right: [FitCorner] = []

    /// The two sides of the crossed `edges`. `origin` lies before the first one.
    init(edges: [(SIMD3<Float>, SIMD3<Float>)], origin: SIMD3<Float>) {
        guard let first = edges.first else { return }
        let toFirst = SIMD2(first.0.x - origin.x, first.0.y - origin.y)
        let toSecond = SIMD2(first.1.x - origin.x, first.1.y - origin.y)
        let isSwapped = NavigationGeometry.cross(toFirst, toSecond) > 0
        left = [FitCorner(vertex: isSwapped ? first.1 : first.0, order: 0)]
        right = [FitCorner(vertex: isSwapped ? first.0 : first.1, order: 1)]
        for (index, edge) in edges.enumerated().dropFirst() {
            add(edge, order: index + 1)
        }
    }

    /// The edge shares one vertex with the last one; its other vertex goes to the other side.
    private mutating func add(_ edge: (SIMD3<Float>, SIMD3<Float>), order: Int) {
        guard let onLeft = left.last?.vertex, let onRight = right.last?.vertex else { return }
        let ways = [
            (gap: simd_distance(edge.0, onLeft), new: edge.1, isLeftShared: true),
            (gap: simd_distance(edge.1, onLeft), new: edge.0, isLeftShared: true),
            (gap: simd_distance(edge.0, onRight), new: edge.1, isLeftShared: false),
            (gap: simd_distance(edge.1, onRight), new: edge.0, isLeftShared: false)
        ]
        guard let best = ways.min(by: { $0.gap < $1.gap }) else { return }
        let corner = FitCorner(vertex: best.new, order: order)
        if best.isLeftShared, simd_distance(best.new, onRight) > Self.sameVertex {
            right.append(corner)
        } else if !best.isLeftShared, simd_distance(best.new, onLeft) > Self.sameVertex {
            left.append(corner)
        }
    }

    /// The vertices where the side turns outward, between two circles of `radius` round the
    /// start and the goal.
    func corners(
        _ turn: FitTurn, from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> [FitCorner] {
        let side = turn == .anticlockwise ? left : right
        guard side.count > 1 else { return side }
        // The path keeps the circles of its ends on the other hand than the corners.
        let other: FitTurn = turn == .anticlockwise ? .clockwise : .anticlockwise
        return side.indices.filter { index in
            let vertex = FitCircle(kind: .point, center: side[index].vertex, radius: 0)
            let before: SIMD2<Float>
            if index > 0 {
                before = FitCircle(kind: .point, center: side[index - 1].vertex, radius: 0).flat
            } else {
                let end = FitCircle(kind: .wall, center: start, radius: radius)
                before = FitTangent(from: end, other, to: vertex, turn)?.exit ?? end.flat
            }
            let after: SIMD2<Float>
            if index + 1 < side.count {
                after = FitCircle(kind: .point, center: side[index + 1].vertex, radius: 0).flat
            } else {
                let end = FitCircle(kind: .wall, center: goal, radius: radius)
                after = FitTangent(from: vertex, turn, to: end, other)?.entry ?? end.flat
            }
            return Self.turnsOutward(
                at: vertex.flat, from: before, to: after, sign: turn.rawValue
            )
        }.map { side[$0] }
    }

    private static func turnsOutward(
        at vertex: SIMD2<Float>, from before: SIMD2<Float>, to after: SIMD2<Float>, sign: Float
    ) -> Bool {
        let back = before - vertex
        let ahead = after - vertex
        guard simd_length(back) > 0, simd_length(ahead) > 0 else { return false }
        let first = simd_normalize(back)
        let second = simd_normalize(ahead)
        let turn = sign * NavigationGeometry.cross(first, second)
        return turn < (simd_dot(first, second) > 0 ? leastTurn : -leastTurn)
    }
}
