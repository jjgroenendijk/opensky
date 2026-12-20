// Open doors and obstacle references over the navmesh: which triangles each one flags,
// and what a step onto them costs. See docs/skyrim/formats/navmesh.md#the-cut.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated struct NavigationObstacleIndex: Sendable {
    var doors: [FormID: NavigationDoorObstacle] = [:]
    var byTriangle: [NavigationTriangleID: [NavigationDoorObstacle]] = [:]
    /// The obstacle references' pieces, by the cell that loaded them.
    var pieces: [CellSceneLocation: [NavigationObstaclePiece]] = [:]
    /// The pieces of animated obstacle references and awake loose bodies, where they were
    /// last cut.
    var moving: [NavigationObstaclePiece] = []
    /// The pieces of loose bodies that sleep, where they went to sleep.
    var settled: [NavigationObstaclePiece] = []
    /// The obstacle references over each triangle. No door check passes them.
    var blocked: [NavigationTriangleID: [FormID]] = [:]
    /// How many cell changes are open; each cut waits until the last one closes.
    var openChanges = 0
    var cutWaits = false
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

    /// The pieces of animated obstacle references and awake loose bodies, where they were
    /// last cut.
    public var movingObstacles: [NavigationObstaclePiece] {
        obstacles.moving
    }

    /// The pieces of sleeping loose bodies, where they were last cut.
    public var settledObstacles: [NavigationObstaclePiece] {
        obstacles.settled
    }

    /// Replaces the moving and the settled obstacle pieces and cuts the triangles again.
    public mutating func setMovingObstacles(
        _ pieces: [NavigationObstaclePiece], settled: [NavigationObstaclePiece] = []
    ) {
        guard pieces != obstacles.moving || settled != obstacles.settled else { return }
        obstacles.moving = pieces
        obstacles.settled = settled
        recutObstacles()
    }

    /// The triangles `door` flags, in triangle order.
    func obstacleTriangles(of door: FormID) -> [NavigationTriangleID] {
        obstacles.byTriangle.compactMap { node, list in
            list.contains { $0.door == door } ? node : nil
        }.sorted()
    }

    /// Runs `body`, then cuts the triangles once if anything in it asked for a cut. A
    /// streaming step that loads and drops several cells cuts once, not twice per cell.
    public mutating func cuttingObstaclesOnce(_ body: (inout Self) -> Void) {
        obstacles.openChanges += 1
        body(&self)
        obstacles.openChanges -= 1
        guard obstacles.openChanges == 0, obstacles.cutWaits else { return }
        obstacles.cutWaits = false
        recutObstacles()
    }

    mutating func recutObstacles() {
        guard obstacles.openChanges == 0 else {
            obstacles.cutWaits = true
            return
        }
        obstacles.byTriangle = [:]
        obstacles.blocked = [:]
        let sorted = obstacles.doors.values.sorted { $0.door.rawValue < $1.door.rawValue }
        for obstacle in sorted {
            for node in cut(by: NavigationDoorSlab(obstacle)) {
                obstacles.byTriangle[node, default: []].append(obstacle)
            }
        }
        let locations = obstacles.pieces.keys.sorted(by: CellSceneLocation.isOrderedBefore)
        let all = locations.flatMap { obstacles.pieces[$0] ?? [] } + obstacles.moving
            + obstacles.settled
        for piece in all {
            guard let slab = NavigationDoorSlab(piece: piece) else { continue }
            for node in cut(by: slab) {
                obstacles.blocked[node, default: []].append(piece.reference)
            }
        }
    }

    /// The triangles `slab` flags, skipping those marked overlapping.
    private func cut(by slab: NavigationDoorSlab) -> [NavigationTriangleID] {
        var nodes: [NavigationTriangleID] = []
        for mesh in navmeshes.values where slab.reaches(mesh.flatBounds) {
            for (index, triangle) in mesh.triangles.enumerated()
                where !triangle.flags.contains(.overlapping) && slab.covers(triangle)
            {
                nodes.append(NavigationTriangleID(navmesh: mesh.formID, triangle: index))
            }
        }
        return nodes
    }

    /// The obstacle references with a piece centre within `radius` of `point`, by FormID.
    public func obstacleCuts(near point: SIMD3<Float>, radius: Float) -> [NavigationObstacleCut] {
        let fixed = (obstacles.pieces.values.flatMap(\.self) + obstacles.settled)
            .map { ($0, false) }
        let near = (fixed + obstacles.moving.map { ($0, true) }).filter { piece, _ in
            let centre = piece.transform * SIMD4(piece.bounds.centre, 1)
            return simd_distance(SIMD3(centre.x, centre.y, centre.z), point) <= radius
        }
        let moving = Dictionary(near.map { ($0.0.reference, $0.1) }) { $0 || $1 }
        return moving.keys.sorted { $0.rawValue < $1.rawValue }.map { reference in
            NavigationObstacleCut(
                reference: reference, triangles: blockedTriangles(of: reference).count,
                isMoving: moving[reference] == true
            )
        }
    }

    /// The triangles an obstacle reference flags, in triangle order.
    func blockedTriangles(of reference: FormID) -> [NavigationTriangleID] {
        obstacles.blocked.compactMap { node, list in list.contains(reference) ? node : nil }
            .sorted()
    }

    /// What a step onto `node` adds for the doors and obstacle references over it, or nil
    /// when one refuses it. An obstacle reference goes through the door check by its own
    /// reference and costs 1 (docs/skyrim/ai/navigation.md#search).
    func obstacleCost(entering node: NavigationTriangleID, query: NavigationPathQuery) -> Float? {
        let blocked = obstacles.blocked[node] ?? []
        let list = obstacles.byTriangle[node] ?? []
        guard !blocked.isEmpty || !list.isEmpty else { return 0 }
        guard
            query.opensDoors,
            !blocked.contains(where: query.doors.refused.contains) else { return nil }
        var cost = Float(blocked.count)
        for obstacle in list {
            guard !query.doors.refused.contains(obstacle.door) else { return nil }
            cost += obstacle.isMinimalUse && !query.doors.ignoresMinimalUse
                ? Self.minimalUseCost : 1
        }
        return cost
    }
}

/// The middle of a door's or an obstacle's box: its thinnest side shrunk by 0.49 of its
/// length on each side. A triangle counts from 128 below the box's bottom up to 16 below
/// its top.
nonisolated struct NavigationDoorSlab {
    static let shrink: Float = 0.49
    static let belowBottom: Float = 128
    static let belowTop: Float = 16

    let center: SIMD3<Float>
    let axes: [SIMD3<Float>]
    let halves: [Float]
    let bottom: Float
    let top: Float
    /// How far the box reaches from its centre along x and along y.
    let flatReach: SIMD2<Float>

    init(center: SIMD3<Float>, axes: [SIMD3<Float>], halves: [Float]) {
        var halves = halves
        let height = zip(axes, halves).reduce(Float(0)) { $0 + abs($1.0.z) * $1.1 }
        bottom = center.z - height
        top = center.z + height
        if let thinnest = halves.indices.min(by: { halves[$0] < halves[$1] }) {
            halves[thinnest] *= 1 - 2 * Self.shrink
        }
        self.center = center
        self.axes = axes
        self.halves = halves
        flatReach = zip(axes, halves).reduce(SIMD2<Float>.zero) { reach, pair in
            reach + abs(SIMD2(pair.0.x, pair.0.y)) * pair.1
        }
    }

    /// Whether the box's x and y ranges meet `bounds`. A box outside them covers no
    /// triangle there, so a cut skips the mesh or the triangle.
    func reaches(_ bounds: (minimum: SIMD2<Float>, maximum: SIMD2<Float>)) -> Bool {
        let middle = SIMD2(center.x, center.y)
        return all(bounds.maximum .>= middle - flatReach)
            && all(bounds.minimum .<= middle + flatReach)
    }

    init(_ obstacle: NavigationDoorObstacle) {
        let transform = obstacle.transform
        let middle = (obstacle.minimum + obstacle.maximum) / 2
        let local = (obstacle.maximum - obstacle.minimum) / 2
        let world = transform * SIMD4(middle, 1)
        let columns = [transform.columns.0, transform.columns.1, transform.columns.2]
        var axes: [SIMD3<Float>] = []
        var halves: [Float] = []
        for (axis, column) in columns.enumerated() {
            let vector = SIMD3(column.x, column.y, column.z)
            let length = simd_length(vector)
            axes.append(length > 0 ? vector / length : .zero)
            halves.append(local[axis] * length)
        }
        self.init(center: SIMD3(world.x, world.y, world.z), axes: axes, halves: halves)
    }

    func covers(_ triangle: RuntimeNavigationTriangle) -> Bool {
        let (first, second, third) = (
            triangle.vertices.first, triangle.vertices.second, triangle.vertices.third
        )
        let low = min(first.z, second.z, third.z)
        let high = max(first.z, second.z, third.z)
        guard high >= bottom - Self.belowBottom, low <= top - Self.belowTop else { return false }
        let flat = [first, second, third].map { SIMD2($0.x, $0.y) }
        let bounds = (
            minimum: simd_min(flat[0], simd_min(flat[1], flat[2])),
            maximum: simd_max(flat[0], simd_max(flat[1], flat[2]))
        )
        guard reaches(bounds) else { return false }
        return overlapsFlat(flat)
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
