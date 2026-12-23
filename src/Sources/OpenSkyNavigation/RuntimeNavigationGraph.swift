// Resident, queryable navigation graph. Each cell contributes
// immutable NAVM geometry. Cross-navmesh edges and teleport doors resolve at
// query time, so residency changes need no callback web or adjacency rebuild.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

nonisolated public struct RuntimeNavigationTriangle: Sendable {
    public let vertices: NavigationTriangleVertices
    /// The numbers of the corners in the navmesh's vertex list.
    let vertexNumbers: SIMD3<UInt16>
    public let centroid: SIMD3<Float>
    public let neighbors: SIMD3<Int16>
    public let flags: NavmeshGeometry.TriangleFlags
    public let isDegenerate: Bool

    /// Whether an actor may stand on it. A large actor keeps off "no large creatures".
    func isWalkable(largeActor: Bool) -> Bool {
        !isDegenerate && !flags.contains(.deleted)
            && !(largeActor && flags.contains(.noLargeCreatures))
    }
}

nonisolated public struct NavigationTriangleVertices: Sendable {
    public let first: SIMD3<Float>
    public let second: SIMD3<Float>
    public let third: SIMD3<Float>
}

nonisolated public struct RuntimeNavigationMesh: Sendable {
    public let formID: FormID
    public let cell: CellSceneLocation
    public let triangles: [RuntimeNavigationTriangle]
    public let edgeLinks: [NavmeshGeometry.EdgeLink]
    public let doorLinksByTriangle: [Int: [FormID]]
    let hasPreferredTriangles: Bool
    /// The smallest and largest x and y of all vertices, so a cut skips a far mesh.
    let flatBounds: (minimum: SIMD2<Float>, maximum: SIMD2<Float>)

    public init(navmesh: Navmesh, cell: CellSceneLocation) {
        formID = navmesh.formID
        self.cell = cell
        edgeLinks = navmesh.geometry.edgeLinks
        triangles = navmesh.geometry.triangles.map { triangle in
            let first = navmesh.geometry.vertices[Int(triangle.vertices.x)]
            let second = navmesh.geometry.vertices[Int(triangle.vertices.y)]
            let third = navmesh.geometry.vertices[Int(triangle.vertices.z)]
            let twiceArea = NavigationGeometry.cross(
                SIMD2(second.x - first.x, second.y - first.y),
                SIMD2(third.x - first.x, third.y - first.y)
            )
            return RuntimeNavigationTriangle(
                vertices: NavigationTriangleVertices(
                    first: first,
                    second: second,
                    third: third
                ),
                vertexNumbers: triangle.vertices,
                centroid: (first + second + third) / 3,
                neighbors: triangle.neighbors,
                flags: triangle.flags,
                isDegenerate: abs(twiceArea) <= NavigationGeometry.epsilon
            )
        }
        hasPreferredTriangles = triangles.contains { $0.flags.contains(.preferred) }
        flatBounds = Self.flatBounds(of: navmesh.geometry.vertices)
        doorLinksByTriangle = Dictionary(
            grouping: navmesh.geometry.doorLinks.filter { $0.triangle >= 0 },
            by: { Int($0.triangle) }
        ).mapValues { links in links.map(\.door).sorted { $0.rawValue < $1.rawValue } }
    }

    private static func flatBounds(
        of vertices: [SIMD3<Float>]
    ) -> (minimum: SIMD2<Float>, maximum: SIMD2<Float>) {
        guard let first = vertices.first else { return (.zero, .zero) }
        var minimum = SIMD2(first.x, first.y)
        var maximum = minimum
        for vertex in vertices.dropFirst() {
            minimum = simd_min(minimum, SIMD2(vertex.x, vertex.y))
            maximum = simd_max(maximum, SIMD2(vertex.x, vertex.y))
        }
        return (minimum, maximum)
    }

    func triangle(_ index: Int) -> RuntimeNavigationTriangle? {
        guard triangles.indices.contains(index) else { return nil }
        return triangles[index]
    }
}

nonisolated public struct RuntimeNavigationDoor: Sendable {
    public let position: SIMD3<Float>
    public let destination: FormID?

    public init(position: SIMD3<Float>, destination: FormID?) {
        self.position = position
        self.destination = destination
    }
}

/// What one built cell gives the graph. An interaction door replaces a door the
/// graph already holds; a placed door only fills a reference no other source named.
nonisolated public struct NavigationCellContents: Sendable {
    public let stateSequence: UInt64
    public let navmeshes: [Navmesh]
    public let interactionDoors: [(reference: UInt32, door: RuntimeNavigationDoor)]
    public let placedDoors: [(reference: UInt32, door: RuntimeNavigationDoor)]
    public let obstacles: [NavigationObstaclePiece]

    public init(
        stateSequence: UInt64,
        navmeshes: [Navmesh],
        interactionDoors: [(reference: UInt32, door: RuntimeNavigationDoor)],
        placedDoors: [(reference: UInt32, door: RuntimeNavigationDoor)],
        obstacles: [NavigationObstaclePiece] = []
    ) {
        self.stateSequence = stateSequence
        self.navmeshes = navmeshes
        self.interactionDoors = interactionDoors
        self.placedDoors = placedDoors
        self.obstacles = obstacles
    }
}

nonisolated public struct RuntimeNavigationGraph: Sendable {
    public private(set) var installedCells: [CellSceneLocation: UInt64] = [:]
    private(set) var cellNavmeshes: [CellSceneLocation: [UInt32]] = [:]
    private(set) var navmeshes: [UInt32: RuntimeNavigationMesh] = [:]
    private var doors: [UInt32: RuntimeNavigationDoor] = [:]
    private var cellDoors: [CellSceneLocation: [UInt32]] = [:]
    private var doorTriangles: [UInt32: [NavigationTriangleID]] = [:]
    private var scratch = NavigationQueryScratch()
    /// Open doors and the triangles under each.
    var obstacles = NavigationObstacleIndex()
    /// Every navmesh of the load order, for the route a search plans first.
    public var routes: NavmeshRouteMap?

    var triangleCount: Int {
        navmeshes.values.reduce(0) { $0 + $1.triangles.count }
    }

    /// Kept on residency changes, because the pathfinder asks once per searched triangle.
    private(set) var hasTeleportDoors = false
    /// Whether any loaded triangle is preferred; such a triangle costs far less to cross.
    private(set) var hasPreferredTriangles = false

    public mutating func setCell(_ location: CellSceneLocation, contents: NavigationCellContents) {
        cuttingObstaclesOnce { graph in graph.installCell(location, contents: contents) }
    }

    private mutating func installCell(
        _ location: CellSceneLocation, contents: NavigationCellContents
    ) {
        uninstallCell(location)
        installedCells[location] = contents.stateSequence
        let meshIDs = contents.navmeshes.map(\.formID.rawValue)
        cellNavmeshes[location] = meshIDs.sorted()
        for navmesh in contents.navmeshes {
            let runtime = RuntimeNavigationMesh(navmesh: navmesh, cell: location)
            navmeshes[navmesh.formID.rawValue] = runtime
            for (triangle, doorIDs) in runtime.doorLinksByTriangle {
                let node = NavigationTriangleID(navmesh: navmesh.formID, triangle: triangle)
                for doorID in doorIDs {
                    doorTriangles[doorID.rawValue, default: []].append(node)
                    doorTriangles[doorID.rawValue]?.sort()
                }
            }
        }
        installDoors(from: contents, at: location)
        obstacles.pieces[location] = contents.obstacles.isEmpty ? nil : contents.obstacles
        refreshTeleportDoors()
        recutObstacles()
    }

    mutating func removeCell(_ location: CellSceneLocation) {
        cuttingObstaclesOnce { graph in graph.uninstallCell(location) }
    }

    private mutating func uninstallCell(_ location: CellSceneLocation) {
        installedCells.removeValue(forKey: location)
        for meshID in cellNavmeshes.removeValue(forKey: location) ?? [] {
            guard let removed = navmeshes.removeValue(forKey: meshID) else { continue }
            for (triangle, doorIDs) in removed.doorLinksByTriangle {
                let node = NavigationTriangleID(navmesh: removed.formID, triangle: triangle)
                for doorID in doorIDs {
                    doorTriangles[doorID.rawValue]?.removeAll { $0 == node }
                    if doorTriangles[doorID.rawValue]?.isEmpty == true {
                        doorTriangles.removeValue(forKey: doorID.rawValue)
                    }
                }
            }
        }
        for doorID in cellDoors.removeValue(forKey: location) ?? [] {
            doors.removeValue(forKey: doorID)
        }
        obstacles.pieces.removeValue(forKey: location)
        refreshTeleportDoors()
        recutObstacles()
    }

    private mutating func refreshTeleportDoors() {
        hasTeleportDoors = doors.values.contains { $0.destination != nil }
        hasPreferredTriangles = navmeshes.values.contains(where: \.hasPreferredTriangles)
    }

    public mutating func retainCells(_ locations: Set<CellSceneLocation>) {
        cuttingObstaclesOnce { graph in
            for location in Array(graph.installedCells.keys) where !locations.contains(location) {
                graph.uninstallCell(location)
            }
        }
    }

    public func projection(
        of point: SIMD3<Float>,
        searchRadius: Float = NavigationPathQuery.defaultProjectionRadius,
        largeActor: Bool = false
    ) -> NavigationProjectionResult {
        var nearest: NavigationProjection?
        let radius = max(0, searchRadius)
        for mesh in navmeshes.values {
            for index in mesh.triangles.indices {
                let triangle = mesh.triangles[index]
                guard triangle.isWalkable(largeActor: largeActor) else { continue }
                let position = NavigationGeometry.closestPoint(on: triangle, to: point)
                let distance = simd_distance(position, point)
                guard distance <= radius else { continue }
                let candidate = NavigationProjection(
                    triangle: NavigationTriangleID(navmesh: mesh.formID, triangle: index),
                    position: position,
                    distance: distance
                )
                if Self.projection(candidate, precedes: nearest) {
                    nearest = candidate
                }
            }
        }
        return nearest.map(NavigationProjectionResult.hit) ?? .miss
    }

    /// The nearest point of each walkable triangle within `radius` of `point`, nearest
    /// first, ties by triangle order.
    public func spots(
        near point: SIMD3<Float>, within radius: Float, largeActor: Bool
    ) -> [SIMD3<Float>] {
        var found: [NavigationProjection] = []
        for mesh in navmeshes.values {
            for index in mesh.triangles.indices {
                let triangle = mesh.triangles[index]
                guard triangle.isWalkable(largeActor: largeActor) else { continue }
                let position = NavigationGeometry.closestPoint(on: triangle, to: point)
                let distance = simd_distance(position, point)
                guard distance <= radius else { continue }
                found.append(NavigationProjection(
                    triangle: NavigationTriangleID(navmesh: mesh.formID, triangle: index),
                    position: position, distance: distance
                ))
            }
        }
        return found.sorted { Self.projection($0, precedes: $1) }.map(\.position)
    }

    /// How far in XY a triangle's nearest point may sit from a point and still count as
    /// straight below it, in world units.
    public static let dropTolerance: Float = 1

    /// The highest walkable triangle point straight below `point`, nil when none lies
    /// under it. An actor placed in the air paths from here while it falls.
    public func dropProjection(
        of point: SIMD3<Float>, largeActor: Bool = false
    ) -> NavigationProjection? {
        var highest: NavigationProjection?
        for mesh in navmeshes.values {
            for index in mesh.triangles.indices {
                let triangle = mesh.triangles[index]
                guard triangle.isWalkable(largeActor: largeActor) else { continue }
                let position = NavigationGeometry.closestPoint(on: triangle, to: point)
                let offset = SIMD2(position.x - point.x, position.y - point.y)
                guard simd_length(offset) <= Self.dropTolerance, position.z <= point.z
                else { continue }
                let candidate = NavigationProjection(
                    triangle: NavigationTriangleID(navmesh: mesh.formID, triangle: index),
                    position: position,
                    distance: point.z - position.z
                )
                if Self.projection(candidate, precedes: highest) {
                    highest = candidate
                }
            }
        }
        return highest
    }

    /// The upward unit normal of the walkable triangle under `point`: the highest one
    /// below a point `rise` above it, else the nearest within `rise`. Nil off the navmesh.
    public func groundNormal(under point: SIMD3<Float>, rise: Float = 64) -> SIMD3<Float>? {
        let lifted = point + SIMD3(0, 0, rise)
        let hit = dropProjection(of: lifted) ?? {
            if case let .hit(near) = projection(of: point, searchRadius: rise) {
                return near
            }
            return nil
        }()
        guard
            let hit, let triangle = mesh(containing: hit.triangle)?.triangle(hit.triangle.triangle)
        else { return nil }
        let corners = triangle.vertices
        let cross = simd_cross(corners.second - corners.first, corners.third - corners.first)
        guard simd_length(cross) > .ulpOfOne else { return nil }
        let normal = simd_normalize(cross)
        return normal.z < 0 ? -normal : normal
    }

    public func pathIsCurrent(
        _ path: NavigationPath,
        target: SIMD3<Float>,
        targetMoveTolerance: Float = NavigationPathQuery.defaultTargetMoveTolerance
    ) -> Bool {
        let cellsAreCurrent = path.cellSequences.allSatisfy { location, sequence in
            installedCells[location] == sequence
        }
        // A path over navmeshes that were not loaded is planned again once one loads.
        let routeIsCurrent = !path.pendingNavmeshes.contains { navmeshes[$0.rawValue] != nil }
        return cellsAreCurrent && routeIsCurrent
            && simd_distance(path.target, target) <= max(0, targetMoveTolerance)
    }

    public func mesh(containing node: NavigationTriangleID) -> RuntimeNavigationMesh? {
        navmeshes[node.navmesh.rawValue]
    }

    /// Every door a path can meet: the loaded teleport doors, the open doors, and the
    /// obstacle references that cut the navmesh. The door check runs on these before a search.
    public var pathDoors: [FormID] {
        let teleports = doors.compactMap { $0.value.destination == nil ? nil : FormID($0.key) }
        return Set(teleports).union(obstacles.doors.keys)
            .union(obstacles.blocked.values.flatMap(\.self))
            .sorted { $0.rawValue < $1.rawValue }
    }

    func door(_ reference: FormID) -> RuntimeNavigationDoor? {
        doors[reference.rawValue]
    }

    func triangles(atDoor reference: FormID) -> [NavigationTriangleID] {
        doorTriangles[reference.rawValue] ?? []
    }

    public func cell(at point: SIMD3<Float>) -> CellSceneLocation? {
        guard case let .hit(projection) = projection(of: point) else { return nil }
        return mesh(containing: projection.triangle)?.cell
    }

    /// Whether `cell` is loaded and holds navmesh data.
    public func hasNavmesh(in cell: CellSceneLocation) -> Bool {
        cellNavmeshes[cell]?.isEmpty == false
    }

    public mutating func findPath(_ query: NavigationPathQuery) -> NavigationPathResult {
        var workspace = NavigationQueryScratch()
        swap(&workspace, &scratch)
        let result = RuntimeNavigationGraph.Pathfinder.findPath(
            query,
            in: self,
            scratch: &workspace
        )
        swap(&workspace, &scratch)
        return result
    }

    private mutating func installDoors(
        from contents: NavigationCellContents,
        at location: CellSceneLocation
    ) {
        var identifiers: [UInt32] = []
        for (reference, door) in contents.interactionDoors {
            doors[reference] = door
            identifiers.append(reference)
        }
        for (reference, door) in contents.placedDoors where doors[reference] == nil {
            doors[reference] = door
            identifiers.append(reference)
        }
        cellDoors[location] = identifiers.sorted()
    }

    private static func projection(
        _ candidate: NavigationProjection,
        precedes current: NavigationProjection?
    ) -> Bool {
        guard let current else { return true }
        if candidate.distance != current.distance {
            return candidate.distance < current.distance
        }
        return candidate.triangle < current.triangle
    }

    public init(
        installedCells: [CellSceneLocation: UInt64] = [:],
        cellNavmeshes: [CellSceneLocation: [UInt32]] = [:],
        navmeshes: [UInt32: RuntimeNavigationMesh] = [:],
        doors: [UInt32: RuntimeNavigationDoor] = [:],
        cellDoors: [CellSceneLocation: [UInt32]] = [:],
        doorTriangles: [UInt32: [NavigationTriangleID]] = [:],
        scratch: NavigationQueryScratch = NavigationQueryScratch()
    ) {
        self.installedCells = installedCells
        self.cellNavmeshes = cellNavmeshes
        self.navmeshes = navmeshes
        self.doors = doors
        self.cellDoors = cellDoors
        self.doorTriangles = doorTriangles
        self.scratch = scratch
        refreshTeleportDoors()
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// Appends the resident navmesh fill and latest valid path using the same
    /// graph the pathfinder queries. A small Z lift prevents coplanar floor
    /// geometry from producing unstable depth ties.
    public func appendWorldOverlay(
        context: WorldOverlayFrameContext,
        path: NavigationPath?,
        to list: inout WorldOverlayDrawList
    ) {
        if context.navmeshOverlayEnabled {
            appendResidentNavmeshes(to: &list)
        }
        if
            context.pathOverlayEnabled,
            let path,
            pathIsCurrent(path, target: path.target)
        {
            appendPath(path, to: &list)
        }
    }

    private func appendResidentNavmeshes(to list: inout WorldOverlayDrawList) {
        let meshes = navmeshes.values.sorted { left, right in
            if left.cell != right.cell {
                return CellSceneLocation.isOrderedBefore(left.cell, right.cell)
            }
            return left.formID.rawValue < right.formID.rawValue
        }
        for mesh in meshes {
            let color = Self.cellColor(mesh.cell)
            for triangle in mesh.triangles
                where !triangle.isDegenerate && !triangle.flags.contains(.deleted)
            {
                list.addTriangle(
                    Self.lift(triangle.vertices.first),
                    Self.lift(triangle.vertices.second),
                    Self.lift(triangle.vertices.third),
                    color: color
                )
            }
        }
    }

    private func appendPath(_ path: NavigationPath, to list: inout WorldOverlayDrawList) {
        let corridorColor = SIMD4<Float>(1, 0.28, 0.04, 0.42)
        for identifier in path.corridor {
            guard let triangle = triangle(identifier), !triangle.isDegenerate else { continue }
            list.addTriangle(
                Self.lift(triangle.vertices.first, amount: 8),
                Self.lift(triangle.vertices.second, amount: 8),
                Self.lift(triangle.vertices.third, amount: 8),
                color: corridorColor
            )
        }
        list.addPolyline(
            path.waypoints.map { Self.lift($0, amount: 12) },
            color: SIMD4(1, 0.95, 0.12, 1)
        )
    }

    private static func lift(_ position: SIMD3<Float>, amount: Float = 4) -> SIMD3<Float> {
        position + SIMD3(0, 0, amount)
    }

    /// Eight high-contrast translucent fills, selected by a deterministic
    /// cell-identity hash. Every navmesh in one cell receives the same color.
    private static func cellColor(_ cell: CellSceneLocation) -> SIMD4<Float> {
        let palette: [SIMD3<Float>] = [
            SIMD3(0.12, 0.78, 1), SIMD3(0.28, 1, 0.45),
            SIMD3(0.82, 0.42, 1), SIMD3(1, 0.62, 0.12),
            SIMD3(0.08, 0.92, 0.78), SIMD3(1, 0.3, 0.52),
            SIMD3(0.55, 0.72, 1), SIMD3(0.78, 1, 0.18)
        ]
        let index: Int
        switch cell {
        case let .exterior(coordinate):
            let x = UInt32(bitPattern: coordinate.x)
            let y = UInt32(bitPattern: coordinate.y)
            index = Int((x &* 1_664_525 &+ y &* 1_013_904_223) % UInt32(palette.count))
        case let .interior(formID):
            index = Int(formID.rawValue % UInt32(palette.count))
        }
        return SIMD4(palette[index], 0.22)
    }
}
