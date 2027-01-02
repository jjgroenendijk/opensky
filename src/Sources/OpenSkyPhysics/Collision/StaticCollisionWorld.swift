// Immutable per-cell static collision world (milestone 4.3). NIF geometry is
// placed in world space through REFR x body x shape transforms, then indexed
// by a small AABB BVH. Streaming owns the resulting value beside CellScene;
// removing the cell releases its shapes + index together.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
public import OpenSkyGameData
public import simd

nonisolated public struct StaticCollisionShape: Sendable {
    public let reference: FormID
    public let transform: float4x4
    public let geometry: NIFCollisionGeometry
    public let bounds: ModelBounds
    /// The MATT material type of this surface, resolved from the Havok material at
    /// build time. Nil when the mesh names none or no MATT matches.
    public let material: FormID?
    /// Another character's controller body: a wall that never counts as ground
    /// (docs/skyrim/physics/character-contacts.md).
    public var isCharacterController = false
    /// The Havok collision layer of the body, where the mesh gives one.
    public var layer: UInt8?
    /// The shape belongs to a body whose outermost shape is the search tree of a mesh.
    public var isMeshTree = false
    /// One value for each triangle of a compressed mesh; empty for any other shape.
    public var welding: [NIFTriangleWelding] = []
    /// Set for a body that a script can move. Nil for one the game fixes in place.
    public var keyframed: KeyframedBody?
    /// How the surface moves now. Nil while it stands still.
    public var motion: SurfaceMotion?

    public init(
        reference: FormID,
        transform: float4x4,
        geometry: NIFCollisionGeometry,
        bounds: ModelBounds,
        material: FormID? = nil
    ) {
        self.reference = reference
        self.transform = transform
        self.geometry = geometry
        self.bounds = bounds
        self.material = material
    }

    public var triangleCount: Int {
        guard case let .triangleSoup(_, indices) = geometry else { return 0 }
        return indices.count / 3
    }
}

/// What the shapes of one keyframed body share.
nonisolated public final class KeyframedBody: Sendable {
    /// Where the build put the reference, without scale.
    public let placement: float4x4
    /// Units and radians per second. Over them a move only places the body.
    public let maximumLinearSpeed: Float
    public let maximumAngularSpeed: Float

    public init(placement: float4x4, maximumLinearSpeed: Float, maximumAngularSpeed: Float) {
        self.placement = placement
        self.maximumLinearSpeed = maximumLinearSpeed
        self.maximumAngularSpeed = maximumAngularSpeed
    }
}

/// The velocity of a moving surface.
nonisolated public struct SurfaceMotion: Equatable, Sendable {
    public let origin: SIMD3<Float>
    public let linear: SIMD3<Float>
    /// Radians per second.
    public let angular: SIMD3<Float>

    public init(origin: SIMD3<Float>, linear: SIMD3<Float>, angular: SIMD3<Float>) {
        self.origin = origin
        self.linear = linear
        self.angular = angular
    }

    func velocity(at point: SIMD3<Float>) -> SIMD3<Float> {
        linear + simd_cross(angular, point - origin)
    }
}

nonisolated public struct StaticCollisionStats: Equatable, Sendable {
    public var modelReferenceCount = 0
    public var collisionModelReferenceCount = 0
    public var bodyCount = 0
    public var filteredBodyCount = 0
    public var shapeCount = 0
    public var triangleCount = 0
    public var unsupportedReachableBlockCount = 0
    public var decodeFailureCount = 0
    public var loadFailureCount = 0
    public var estimatedBytes = 0

    public mutating func add(_ other: StaticCollisionStats) {
        modelReferenceCount += other.modelReferenceCount
        collisionModelReferenceCount += other.collisionModelReferenceCount
        bodyCount += other.bodyCount
        filteredBodyCount += other.filteredBodyCount
        shapeCount += other.shapeCount
        triangleCount += other.triangleCount
        unsupportedReachableBlockCount += other.unsupportedReachableBlockCount
        decodeFailureCount += other.decodeFailureCount
        loadFailureCount += other.loadFailureCount
        estimatedBytes += other.estimatedBytes
    }

    public init(
        modelReferenceCount: Int = 0,
        collisionModelReferenceCount: Int = 0,
        bodyCount: Int = 0,
        filteredBodyCount: Int = 0,
        shapeCount: Int = 0,
        triangleCount: Int = 0,
        unsupportedReachableBlockCount: Int = 0,
        decodeFailureCount: Int = 0,
        loadFailureCount: Int = 0,
        estimatedBytes: Int = 0
    ) {
        self.modelReferenceCount = modelReferenceCount
        self.collisionModelReferenceCount = collisionModelReferenceCount
        self.bodyCount = bodyCount
        self.filteredBodyCount = filteredBodyCount
        self.shapeCount = shapeCount
        self.triangleCount = triangleCount
        self.unsupportedReachableBlockCount = unsupportedReachableBlockCount
        self.decodeFailureCount = decodeFailureCount
        self.loadFailureCount = loadFailureCount
        self.estimatedBytes = estimatedBytes
    }
}

nonisolated public struct StaticCollisionSet: Sendable {
    public let location: CellSceneLocation?
    public let shapes: [StaticCollisionShape]
    public let stats: StaticCollisionStats
    public var buildDurationMS: Double
    /// The bodies of the cell's obstacle references that cut the navmesh.
    public var navigationObstacles: [NavigationObstaclePiece] = []
    /// The bodies of the cell's doors that cut the navmesh while the door is not closed.
    public var doorPieces: [NavigationObstaclePiece] = []
    /// The box around every body the game fixes in place, solid or not, which the local map
    /// measures. A door's fixed part counts, though its shapes are kept apart.
    public var fixedBodyBounds: ModelBounds?
    private let index: BoundsSpatialIndex
    /// The indices in `shapes` of each reference's keyframed shapes.
    private let keyframedShapes: [FormID: [Int]]

    public init(
        location: CellSceneLocation?,
        shapes: [StaticCollisionShape],
        stats: StaticCollisionStats,
        buildDurationMS: Double = 0
    ) {
        self.location = location
        self.shapes = shapes
        self.stats = stats
        self.buildDurationMS = buildDurationMS
        index = BoundsSpatialIndex(bounds: shapes.map(\.bounds))
        keyframedShapes = Dictionary(
            grouping: shapes.indices.filter { shapes[$0].keyframed != nil }
        ) { shapes[$0].reference }
    }

    /// The shapes of `reference` that a script can move, where the build put them.
    public func keyframedShapes(of reference: FormID) -> [StaticCollisionShape] {
        keyframedShapes[reference]?.map { shapes[$0] } ?? []
    }

    public static let empty = StaticCollisionSet(
        location: nil,
        shapes: [],
        stats: StaticCollisionStats()
    )

    /// The same set with more shapes, such as solid primitives placed after the models.
    public func adding(_ extra: [StaticCollisionShape]) -> Self {
        guard !extra.isEmpty else { return self }
        var stats = stats
        stats.shapeCount += extra.count
        var set = Self(
            location: location, shapes: shapes + extra, stats: stats,
            buildDurationMS: buildDurationMS
        )
        set.navigationObstacles = navigationObstacles
        set.doorPieces = doorPieces
        set.fixedBodyBounds = fixedBodyBounds
        return set
    }

    var indexNodeCount: Int {
        index.nodeCount
    }

    public func candidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        index.query(overlapping: bounds)
            .map { shapes[$0] }
            .filter { $0.bounds.overlaps(bounds) }
    }

    /// The shapes whose bounds the segment passes through, nearer tree nodes first.
    /// `visit` gets each shape and its index in `shapes`, and returns the walk limit
    /// that `BoundsSpatialIndex.walk(along:visit:)` describes.
    public func walk(
        along segment: RaySegment,
        visit: (StaticCollisionShape, Int) -> Float
    ) {
        index.walk(along: segment) { element in
            let shape = shapes[element]
            guard segment.entry(into: shape.bounds) != nil else { return .infinity }
            return visit(shape, element)
        }
    }
}

nonisolated extension ModelBounds {
    public func overlaps(_ other: ModelBounds) -> Bool {
        min.x <= other.max.x && max.x >= other.min.x
            && min.y <= other.max.y && max.y >= other.min.y
            && min.z <= other.max.z && max.z >= other.min.z
    }
}
