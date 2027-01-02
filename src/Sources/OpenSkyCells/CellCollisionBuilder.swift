// NIF collision placement + per-cell world assembly. Input placements come
// from CellSceneBuilder's already-resolved ESM references; this layer owns no
// plugin parsing and can be tested with synthetic NIF collision models.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyRendering
public import OpenSkyWorldState
public import simd

nonisolated public struct CellCollisionPlacement: Sendable {
    public let reference: FormID
    public let modelPath: String
    public let transform: float4x4
    /// Session-stable identity of the reference, where the build retained one.
    /// A dynamic body is registered under it, because a rigid body outlives the
    /// scene it was built in and a raw FormID is not stable across plugins.
    public let key: ReferenceKey?
    /// The placement's own position, euler rotation, and uniform XSCL scale,
    /// kept apart from `transform` because a simulated body integrates a pose
    /// rather than a matrix.
    public let placement: PlacedReference.Placement
    public let scale: Float
    /// The motion type a script set, which overrides the model's own.
    public var motionType: ReferenceMotionType?
    /// What an arrow or a bolt shows of its model; nil for any other base.
    public var ammunition: AmmunitionLook?
    /// A script set `motionType`, not the base.
    public var hasScriptedMotion = false
    /// The base is a `STAT` or `SCOL`, which fixes every body of a mesh with the Havok flag.
    public var isStatic = false
    /// The reference hangs from another one (`XATR`), which makes its bodies keyframed.
    public var isAttached = false
    /// The base has header flag 0x02000000: its bodies on a navmesh-cutting layer cut.
    public var isNavmeshObstacle = false
    /// See `PlacedReference.skipsSettling`.
    public var skipsSettling = false
    /// A door that is no load door and no sliding door: its bodies cut while it is not closed.
    public var isCuttingDoor = false

    public init(
        reference: FormID,
        modelPath: String,
        transform: float4x4,
        key: ReferenceKey? = nil,
        placement: PlacedReference.Placement = PlacedReference.Placement(
            position: .zero, rotation: .zero
        ),
        scale: Float = 1
    ) {
        self.reference = reference
        self.modelPath = modelPath
        self.transform = transform
        self.key = key
        self.placement = placement
        self.scale = scale
    }
}

/// The three running totals a cell's collision build carries, bundled so the
/// per-placement step can take one `inout` instead of three.
nonisolated public struct CellCollisionAccumulator: Sendable {
    public var shapes: [StaticCollisionShape] = []
    public var dynamicBodies: [DynamicBodyPlacement] = []
    public var stats = StaticCollisionStats()
    public var navigationObstacles: [NavigationObstaclePiece] = []
    public var doorPieces: [NavigationObstaclePiece] = []
    /// The box around the bodies fixed in place.
    public var fixedBodyBounds: ModelBounds?
    var trapBodies: [CellTrapBody] = []

    mutating func include(fixedBodies boxes: [ModelBounds]) {
        fixedBodyBounds = boxes.reduce(fixedBodyBounds) { whole, box in
            whole?.union(box) ?? box
        }
    }

    /// The per-model tallies that hold whether or not any body is placed.
    mutating func record(model: NIFCollisionModel) {
        if !model.bodies.isEmpty {
            stats.collisionModelReferenceCount += 1
        }
        stats.bodyCount += model.bodies.count
        stats.filteredBodyCount += model.filteredBodyCount
        stats.unsupportedReachableBlockCount += model.unsupportedReachableBlocks.values
            .reduce(0, +)
        stats.decodeFailureCount += model.decodeFailures.count
    }
}

/// Both collision products of one cell's placements: the immutable set the
/// broadphase indexes, and the bodies the dynamic world simulates.
nonisolated public struct CellCollisionProducts: Sendable {
    public var collision: StaticCollisionSet
    public var dynamicBodies: [DynamicBodyPlacement] = []
    public var trapBodies: [CellTrapBody] = []
}

nonisolated public struct CellCollisionPartitionKey: Hashable, Sendable {
    public let modelKey: String
    let bodyIndex: Int
    let shapeIndex: Int

    init(_ modelKey: String, _ bodyIndex: Int, _ shapeIndex: Int) {
        self.modelKey = modelKey
        self.bodyIndex = bodyIndex
        self.shapeIndex = shapeIndex
    }
}

nonisolated public struct CellCollisionPartitionCache: Sendable {
    private var entries: [
        CellCollisionPartitionKey: StaticCollisionPartitionResult
    ] = [:]

    mutating func partitions(
        key: CellCollisionPartitionKey,
        geometry: NIFCollisionGeometry,
        welding: [NIFTriangleWelding] = []
    ) -> StaticCollisionPartitionResult {
        if let cached = entries[key] {
            return cached
        }
        let partitions = StaticCollisionShape.partitions(for: geometry, welding: welding)
        entries[key] = partitions
        return partitions
    }

    public mutating func evict(dropping modelKeys: Set<String>) {
        entries = entries.filter { key, _ in
            !modelKeys.contains(NIFCollisionLibrary.fileKey(of: key.modelKey))
        }
    }

    func contains(_ key: CellCollisionPartitionKey) -> Bool {
        entries[key] != nil
    }

    var count: Int {
        entries.count
    }
}

/// Where one decoded shape lands in the world, bundled so the placement call
/// stays inside the strict parameter cap.
nonisolated struct ShapePlacement: Sendable {
    let key: CellCollisionPartitionKey
    let transform: float4x4
    let reference: FormID
    let layer: UInt8
    let isMeshTree: Bool
    var keyframed: KeyframedBody?
}

nonisolated public struct CellCollisionGridEntry: Sendable {
    public let coordinate: CellCoordinate
    public let collision: StaticCollisionSet?
}

nonisolated public struct CellCollisionGridResult: Sendable {
    public let entries: [CellCollisionGridEntry]

    public var stats: StaticCollisionStats {
        entries.compactMap(\.collision).reduce(into: StaticCollisionStats()) {
            $0.add($1.stats)
        }
    }

    public var voidCellCount: Int {
        entries.count(where: { $0.collision == nil })
    }

    public var passesAcceptance: Bool {
        let stats = stats
        return stats.loadFailureCount == 0
            && stats.decodeFailureCount == 0
            && stats.unsupportedReachableBlockCount == 0
    }
}

nonisolated public enum CellCollisionGridProbe: Sendable {
    public static func run(
        builder: CellSceneBuilder,
        worldspaceEditorID: String,
        center: CellCoordinate,
        radius: Int32
    ) throws -> CellCollisionGridResult {
        var entries: [CellCollisionGridEntry] = []
        for y in (center.y - radius) ... (center.y + radius) {
            for x in (center.x - radius) ... (center.x + radius) {
                let coordinate = CellCoordinate(x: x, y: y)
                do {
                    try entries.append(CellCollisionGridEntry(
                        coordinate: coordinate,
                        collision: builder.collisionBuilder.buildStaticCollision(
                            worldspaceEditorID: worldspaceEditorID,
                            gridX: x,
                            gridY: y
                        )
                    ))
                } catch let error as CellSceneError {
                    guard case .cellNotFound = error else { throw error }
                    entries.append(CellCollisionGridEntry(
                        coordinate: coordinate,
                        collision: nil
                    ))
                }
            }
        }
        return CellCollisionGridResult(entries: entries)
    }
}

nonisolated extension CellSceneBuilder {
    /// Off runs every mesh, texture, and collision decode serially on the build thread.
    public var decodesInParallel: Bool {
        get { meshes.decodesInParallel }
        set {
            meshes.decodesInParallel = newValue
            collisionModels?.decodesInParallel = newValue
        }
    }
}

nonisolated extension CellSceneBuilder.CellCollisionBuilder {
    /// Resolves model-bearing placements independently of render load.
    /// Collision-only NIFs stay physical when no drawable mesh uploads.
    nonisolated public func resolveCollisionPlacements(
        refs: [PlacedReference],
        keys: [FormID: ReferenceKey] = [:],
        motionTypes: [FormID: ReferenceMotionType] = [:]
    ) -> [CellCollisionPlacement] {
        guard !refs.isEmpty else { return [] }
        let statIndex = owner.modelIndex.statIndexBuildingIfNeeded()
        let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        return refs.compactMap { ref in
            guard
                let base = owner.modelIndex.resolveBase(
                    formID: ref.base.rawValue,
                    statIndex: statIndex,
                    modelBaseIndex: modelBaseIndex
                ),
                let modelPath = ref.modelOverride ?? base.modelPath
            else { return nil }
            var placement = CellCollisionPlacement(
                reference: ref.formID,
                modelPath: modelPath,
                transform: MatrixMath.placement(
                    position: ref.placement.position,
                    rotation: ref.placement.rotation,
                    scale: ref.scale
                ),
                key: keys[ref.formID],
                placement: ref.placement,
                scale: ref.scale
            )
            placement.ammunition = ref.ammunitionLook(baseType: base.recordType)
            // A static never moves, even where its mesh carries a simulated body,
            // such as wall-mounted antlers (CK wiki, Bethesda Tutorial Clutter).
            placement.motionType = motionTypes[ref.formID]
                ?? (base.recordType == "STAT" ? .keyframed : nil)
            placement.isStatic = ["STAT", "SCOL"].contains(base.recordType)
            placement.isAttached = ref.details.links["XATR"] != nil
            placement.hasScriptedMotion = motionTypes[ref.formID] != nil
            placement.isNavmeshObstacle = base.isNavmeshObstacle
            placement.skipsSettling = ref.skipsSettling
            placement.isCuttingDoor = ref.teleportDestination == nil
                && modelBaseIndex[ref.base.rawValue].map {
                    $0.recordType == "DOOR" && !$0.isSlidingDoor
                } == true
            return placement
        }
    }

    /// Collision-only exterior build for CLI stats. Same ref discovery,
    /// transforms, filters, cache as full scene build; no render upload.
    nonisolated public func buildStaticCollision(
        worldspaceEditorID: String,
        gridX: Int32,
        gridY: Int32
    ) throws -> StaticCollisionSet {
        _ = owner.collisionModels?.drainTouchedKeys()
        let localized = owner.file.isLocalized
        let world = try owner.records.worldChildrenGroup(
            editorID: worldspaceEditorID,
            localized: localized
        )
        guard
            let found = owner.recordIndex.findCell(
                in: world, gridX: gridX, gridY: gridY, localized: localized
            )
        else {
            throw CellSceneError.cellNotFound(
                worldspaceEditorID: worldspaceEditorID,
                gridX: gridX,
                gridY: gridY
            )
        }
        var counts = BuildCounts()
        let localRefs = owner.referenceBuilder.collectReferences(in: found, counts: &counts)
        let coordinate = CellCoordinate(x: gridX, y: gridY)
        let refs = owner.doorTransitions.exteriorReferences(
            local: localRefs,
            world: world,
            coordinate: coordinate,
            localized: localized
        )
        return buildStaticCollision(refs: refs, location: .exterior(coordinate))
    }

    nonisolated public func buildStaticCollision(
        refs: [PlacedReference],
        location: CellSceneLocation
    ) -> StaticCollisionSet {
        buildCollisionProducts(refs: refs, location: location).collision
    }

    /// The solid set and the dynamic bodies of one cell's references.
    ///
    /// - Parameter keys: FormID -> `ReferenceKey` for the same references, so a
    ///   simulated body can be registered under an identity that survives the
    ///   cell being rebuilt. A reference with no key contributes static shapes
    ///   only, which is what a build with no reference retention wants.
    nonisolated public func buildCollisionProducts(
        refs: [PlacedReference],
        location: CellSceneLocation,
        keys: [FormID: ReferenceKey] = [:],
        motionTypes: [FormID: ReferenceMotionType] = [:]
    ) -> CellCollisionProducts {
        let started = Stopwatch()
        var products = buildCollisionProducts(
            placements: resolveCollisionPlacements(
                refs: refs, keys: keys, motionTypes: motionTypes
            ),
            location: location
        )
        products.collision.buildDurationMS = started.milliseconds
        return products
    }

    /// Places every model-bearing reference, routing each body to the immutable set
    /// or the dynamic world. `NIFRigidBodyDynamics.isSimulated` (a simulated motion
    /// system and positive mass) decides (docs/skyrim/formats/nif-collision.md). A body
    /// with no runtime key or no convex volume stays static.
    nonisolated public func buildCollisionProducts(
        placements: [CellCollisionPlacement],
        location: CellSceneLocation
    ) -> CellCollisionProducts {
        guard let collisionModels = owner.collisionModels else {
            return CellCollisionProducts(collision: StaticCollisionSet(
                location: location,
                shapes: [],
                stats: StaticCollisionStats()
            ))
        }
        let started = Stopwatch()
        let materialTypes = owner.modelIndex.materialTypeIndexBuildingIfNeeded()
        owner.loadPhases.measure(.collision) {
            collisionModels.predecode(paths: placements.map(\.modelPath))
        }
        defer { collisionModels.dropPredecoded() }
        var accumulator = CellCollisionAccumulator()
        accumulator.stats.modelReferenceCount = placements.count
        for placement in placements {
            router.route(
                placement: placement,
                library: collisionModels,
                materialTypes: materialTypes,
                into: &accumulator
            )
        }
        let duration = started.milliseconds
        var stats = accumulator.stats
        stats.estimatedBytes += accumulator.shapes.count
            * MemoryLayout<StaticCollisionShape>.stride
        var collision = StaticCollisionSet(
            location: location, shapes: accumulator.shapes, stats: stats, buildDurationMS: duration
        )
        collision.navigationObstacles = accumulator.navigationObstacles
        collision.doorPieces = accumulator.doorPieces
        collision.fixedBodyBounds = accumulator.fixedBodyBounds
        return CellCollisionProducts(
            collision: collision, dynamicBodies: accumulator.dynamicBodies,
            trapBodies: accumulator.trapBodies
        )
    }

    nonisolated public func evictCollisionPartitions(dropping keys: Set<String>) {
        owner.collisionPartitionCache.evict(dropping: keys)
    }
}
