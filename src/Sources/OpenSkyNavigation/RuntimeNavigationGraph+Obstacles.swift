// Open doors over the navmesh: which triangles each one flags, and what a step onto them
// costs. See docs/formats/navmesh.md#door-obstacles.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated struct NavigationObstacleIndex: Sendable {
    var doors: [FormID: NavigationDoorObstacle] = [:]
    var byTriangle: [NavigationTriangleID: [NavigationDoorObstacle]] = [:]
}

nonisolated extension RuntimeNavigationGraph {
    /// `fMinimalUsePathingCost`.
    public static let minimalUseCost: Float = 409_600

    /// Replaces the open doors. Only a change cuts the triangles again.
    public mutating func setDoorObstacles(_ list: [NavigationDoorObstacle]) {
        let doors = Dictionary(list.map { ($0.door, $0) }) { first, _ in first }
        guard doors != obstacles.doors else { return }
        obstacles.doors = doors
        recutObstacles()
    }

    /// The triangles `door` flags, in triangle order.
    public func obstacleTriangles(of door: FormID) -> [NavigationTriangleID] {
        obstacles.byTriangle.compactMap { node, list in
            list.contains { $0.door == door } ? node : nil
        }.sorted()
    }

    mutating func recutObstacles() {
        obstacles.byTriangle = [:]
        let sorted = obstacles.doors.values.sorted { $0.door.rawValue < $1.door.rawValue }
        guard !sorted.isEmpty else { return }
        for obstacle in sorted {
            let slab = NavigationDoorSlab(obstacle)
            for mesh in navmeshes.values {
                for (index, triangle) in mesh.triangles.enumerated()
                    where !triangle.flags.contains(.overlapping) && slab.covers(triangle)
                {
                    let node = NavigationTriangleID(navmesh: mesh.formID, triangle: index)
                    obstacles.byTriangle[node, default: []].append(obstacle)
                }
            }
        }
    }

    /// What a step onto `node` adds for the doors over it, or nil when one refuses it.
    func obstacleCost(entering node: NavigationTriangleID, query: NavigationPathQuery) -> Float? {
        guard let list = obstacles.byTriangle[node] else { return 0 }
        guard query.opensDoors else { return nil }
        var cost: Float = 0
        for obstacle in list {
            guard !query.doors.refused.contains(obstacle.door) else { return nil }
            cost += obstacle.isMinimalUse && !query.doors.ignoresMinimalUse
                ? Self.minimalUseCost : 1
        }
        return cost
    }
}

/// The middle of a door's box: its thinnest side shrunk by 0.49 of its length on each side,
/// with a height window from 16 below to 128 above.
nonisolated struct NavigationDoorSlab {
    static let shrink: Float = 0.49
    static let below: Float = 16
    static let above: Float = 128

    let center: SIMD3<Float>
    let axes: [SIMD3<Float>]
    let halves: [Float]

    init(_ obstacle: NavigationDoorObstacle) {
        let transform = obstacle.transform
        let middle = (obstacle.minimum + obstacle.maximum) / 2
        let local = (obstacle.maximum - obstacle.minimum) / 2
        let world = transform * SIMD4(middle, 1)
        center = SIMD3(world.x, world.y, world.z)
        let columns = [transform.columns.0, transform.columns.1, transform.columns.2]
        var axes: [SIMD3<Float>] = []
        var halves: [Float] = []
        for (axis, column) in columns.enumerated() {
            let vector = SIMD3(column.x, column.y, column.z)
            let length = simd_length(vector)
            axes.append(length > 0 ? vector / length : .zero)
            halves.append(local[axis] * length)
        }
        if let thinnest = halves.indices.min(by: { halves[$0] < halves[$1] }) {
            halves[thinnest] *= 1 - 2 * Self.shrink
        }
        self.axes = axes
        self.halves = halves
    }

    func covers(_ triangle: RuntimeNavigationTriangle) -> Bool {
        let corners = [
            triangle.vertices.first, triangle.vertices.second, triangle.vertices.third
        ]
        let height = zip(axes, halves).reduce(Float(0)) { $0 + abs($1.0.z) * $1.1 }
        let low = corners.map(\.z).min() ?? 0
        let high = corners.map(\.z).max() ?? 0
        guard high >= center.z - height - Self.below, low <= center.z + height + Self.above
        else { return false }
        return overlapsFlat(corners.map { SIMD2($0.x, $0.y) })
    }

    /// Separating axes in the ground plane: the box's two flat sides and the triangle's edges.
    private func overlapsFlat(_ corners: [SIMD2<Float>]) -> Bool {
        let middle = SIMD2(center.x, center.y)
        let flat = zip(axes, halves).map { (SIMD2($0.x, $0.y), $1) }
        var tests = flat.compactMap { simd_length($0.0) > 0 ? simd_normalize($0.0) : nil }
        for index in 0 ..< 3 {
            let edge = corners[(index + 1) % 3] - corners[index]
            if simd_length(edge) > 0 {
                tests.append(simd_normalize(SIMD2(-edge.y, edge.x)))
            }
        }
        for axis in tests {
            let reach = flat.reduce(Float(0)) { $0 + abs(simd_dot($1.0, axis)) * $1.1 }
            let at = simd_dot(middle, axis)
            let points = corners.map { simd_dot($0, axis) }
            if (points.max() ?? 0) < at - reach || (points.min() ?? 0) > at + reach {
                return false
            }
        }
        return true
    }
}
