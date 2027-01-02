// Multi-cell scene composition (milestone 3.2): the streaming controller's
// container for built cells. Pure value logic — holds CellScenes by grid
// coordinate, recomposes them into one RenderScene via RenderScene(merging:)
// after a load/unload diff (CellGridManager). No Metal calls of its own; the
// renderer receives the composed scene through Renderer.setScene.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyTerrain
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// Built cells currently resident, keyed by exterior grid coordinate.
/// add/remove mirror the streaming controller's load/unload; composedScene
/// rebuilds the drawable union after each change.
nonisolated public struct CellSceneComposition {
    private struct DynamicDraw {
        let placingCell: CellCoordinate
        var occupiedCell: CellCoordinate?
        var scene: RenderScene
    }

    public private(set) var cells: [CellCoordinate: CellScene] = [:] {
        didSet {
            if batchDepth == 0 {
                reindexResidents()
            }
        }
    }

    /// Above zero inside `batch`, which rebuilds the resident indexes once at its end.
    private var batchDepth = 0

    /// Rises each time the resident cells or their references change, so a reader can
    /// keep an index over them until the next change.
    public private(set) var residentRevision: UInt64 = 0

    /// Every resident ACHR by key, so a per-actor read is one dictionary hit.
    public private(set) var actorPlacements: [ReferenceKey: ResidentActorPlacement] = [:]

    /// Kept apart from `cells`, so a collision query walks small values and does not
    /// copy each whole `CellScene` out of the dictionary.
    private var residentCollision: [StaticCollisionSet] = []
    /// Each resident cell's triggers in (x, y) cell order, so a query copies no scene.
    public private(set) var residentTriggers: [TriggerVolumeSet] = []
    private var residentWater: [WaterVolumeSet] = []
    /// Each resident cell's shapes that only the use key's pick meets.
    public private(set) var residentPickVolumes: [StaticCollisionSet] = []
    private var residentDrawn: [[UInt32: [DrawnReference]]] = []
    /// `actorEntries()`, merged when residency changes rather than on each read.
    private var residentActors: [RuntimeReferenceEntry] = []
    private var residentActorsByKey: [ReferenceKey: RuntimeReferenceEntry] = [:]
    /// Per-frame reference lookups walk this, in grid order, instead of copying scenes.
    private var residentReferences: [(
        location: CellSceneLocation?,
        references: RuntimeReferenceIndex
    )] = []
    /// The grid coordinate of each entry in `residentReferences`.
    private var residentCoordinates: [CellCoordinate] = []
    /// The first entry of `residentReferences` in grid order that holds each key, so a
    /// lookup reads one index rather than asking every cell in turn.
    private var residentCellOfKey: [ReferenceKey: Int] = [:]
    /// `referenceEntries()` as one index, built on the first read after residency changes.
    private var mergedReferences: RuntimeReferenceIndex?
    public private(set) var distantLOD: DistantLODScene?
    /// Per-reference draw data detached from the placing cell's bulk scene.
    /// It can therefore outlive that cell while its occupied cell is resident.
    private var dynamicDraws: [UInt32: DynamicDraw] = [:]
    /// Each cell's scene without the references it hands to dynamic draws, kept with
    /// that reference set, so a recompose does not filter every cell again.
    private var detachedScenes: [CellCoordinate: (detached: Set<UInt32>, scene: RenderScene)] = [:]

    public var cellCount: Int {
        cells.count
    }

    /// Coordinates currently resident — the `loaded` set fed back into
    /// CellGridManager.update.
    public var coordinates: Set<CellCoordinate> {
        Set(cells.keys)
    }

    @discardableResult
    public mutating func setCell(_ scene: CellScene, at coordinate: CellCoordinate) -> CellScene? {
        let references = Set(scene.dynamicBodies.map(\.reference.rawValue))
        dynamicDraws = dynamicDraws.filter { reference, draw in
            draw.placingCell != coordinate || references.contains(reference)
        }
        for reference in references.sorted() {
            let occupied = dynamicDraws[reference]?.occupiedCell ?? coordinate
            dynamicDraws[reference] = DynamicDraw(
                placingCell: coordinate,
                occupiedCell: occupied,
                scene: scene.renderScene.dynamicReferenceScene(reference)
            )
        }
        detachedScenes.removeValue(forKey: coordinate)
        let replaced = cells.updateValue(scene, forKey: coordinate)
        refreshDetachedScenes()
        return replaced
    }

    @discardableResult
    public mutating func removeCell(at coordinate: CellCoordinate) -> CellScene? {
        let removed = cells.removeValue(forKey: coordinate)
        detachedScenes.removeValue(forKey: coordinate)
        for reference in dynamicDraws.keys.sorted() {
            guard var draw = dynamicDraws[reference] else { continue }
            if draw.occupiedCell == coordinate {
                draw.occupiedCell = nil
            }
            if draw.placingCell == coordinate, draw.occupiedCell == nil {
                dynamicDraws.removeValue(forKey: reference)
            } else {
                dynamicDraws[reference] = draw
            }
        }
        refreshDetachedScenes()
        return removed
    }

    /// Moves each live dynamic draw under the exterior cell its body occupies.
    /// Returns true only when a scene recomposition is necessary.
    public mutating func setDynamicDrawOwnership(_ ownership: [UInt32: CellCoordinate]) -> Bool {
        var changed = false
        for reference in dynamicDraws.keys.sorted() {
            guard var draw = dynamicDraws[reference] else { continue }
            let occupied = ownership[reference]
            if draw.occupiedCell != occupied {
                draw.occupiedCell = occupied
                dynamicDraws[reference] = draw
                changed = true
            }
        }
        return changed
    }

    /// Union of the resident cells' draw lists via RenderScene(merging:) —
    /// cell scenes carry absolute world matrices, so no re-transform. Cells
    /// merge in (x, y) coordinate order: dictionary iteration order is
    /// nondeterministic, and the composed draw order must be stable across
    /// recompositions (deterministic frames, testable output).
    public func composedScene() -> RenderScene {
        let ordered = cells.sorted { lhs, rhs in
            (lhs.key.x, lhs.key.y) < (rhs.key.x, rhs.key.y)
        }
        let draws = dynamicDraws.sorted { $0.key < $1.key }
        var scenes: [RenderScene] = []
        for (coordinate, cell) in ordered {
            scenes.append(detachedScenes[coordinate]?.scene ?? cell.renderScene)
            scenes.append(contentsOf: draws.compactMap {
                $0.value.occupiedCell == coordinate ? $0.value.scene : nil
            })
        }
        if let distantLOD {
            scenes.append(distantLOD.renderScene)
        }
        return RenderScene(merging: scenes)
    }

    @discardableResult
    public mutating func setDistantLOD(_ scene: DistantLODScene?) -> DistantLODScene? {
        let old = distantLOD
        distantLOD = scene
        return old
    }

    /// Union of the mesh + texture cache keys every resident cell uses -- the
    /// keep-set streaming hands the libraries on unload so assets no resident
    /// cell references are evicted (docs/skyrim/world/cell-streaming.md).
    public func residentAssets() -> CellAssets {
        var meshKeys: Set<String> = []
        var textureKeys: Set<String> = []
        for scene in cells.values {
            meshKeys.formUnion(scene.assets.meshKeys)
            textureKeys.formUnion(scene.assets.textureKeys)
        }
        if let distantLOD {
            meshKeys.formUnion(distantLOD.assets.meshKeys)
            textureKeys.formUnion(distantLOD.assets.textureKeys)
        }
        return CellAssets(meshKeys: meshKeys, textureKeys: textureKeys)
    }

    /// Closest teleport door across resident exterior cells, bounded by the
    /// interaction radius. Metadata is tiny + immutable; scan cost is small
    /// beside one frame's draw work.
    public func nearestDoor(to position: SIMD3<Float>, within radius: Float) -> PlacedDoor? {
        cells.values
            .flatMap(\.doors)
            .filter { simd_distance($0.position, position) <= radius }
            .min { lhs, rhs in
                simd_distance_squared(lhs.position, position)
                    < simd_distance_squared(rhs.position, position)
            }
    }

    public func interaction(reference: FormID) -> PlacedInteraction? {
        for scene in cells.values {
            if let interaction = scene.interactions[reference] {
                return interaction
            }
        }
        return nil
    }

    /// Runtime reference lookup across resident cells. Linear over a few cells, with a
    /// dictionary hit per cell.
    public func referenceEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        guard let cell = residentCellOfKey[key] else { return nil }
        return residentReferences[cell].references[key]
    }

    public func referenceEntry(formID: FormID) -> RuntimeReferenceEntry? {
        for resident in residentReferences {
            if let entry = resident.references.entry(for: formID) {
                return entry
            }
        }
        return nil
    }

    private static func mergedActorEntries(
        _ cells: [CellCoordinate: CellScene]
    ) -> [RuntimeReferenceEntry] {
        var seen = Set<ReferenceKey>()
        return cells.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
            .flatMap(\.value.references.sortedActorEntries)
            .filter { seen.insert($0.key).inserted }
    }

    /// Every resident placement, ordered by cell and then stable reference
    /// identity. Package conditions may name a disabled non-actor REFR.
    public func referenceEntries() -> [RuntimeReferenceEntry] {
        cells.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
            .flatMap { $0.value.references.sortedEntries() }
    }

    /// `referenceEntries()` as one index. A later cell in grid order wins a
    /// repeated key. Mutating, because it keeps the index until residency changes.
    public mutating func mergedReferenceIndex() -> RuntimeReferenceIndex {
        if let mergedReferences {
            return mergedReferences
        }
        let merged = RuntimeReferenceIndex(entries: referenceEntries())
        mergedReferences = merged
        return merged
    }

    /// Every resident cell's load summary, in `actorEntries()` grid order.
    public func actorSummaries() -> [CellLoadSummary] {
        cells.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
            .map(\.value.summary)
    }

    public func door(reference: FormID) -> PlacedDoor? {
        cells.values
            .flatMap(\.doors)
            .first { $0.reference == reference }
    }

    /// Ground query over resident full cells. Cell ownership uses same floor
    /// division as streaming, including negative coordinates and exact border
    /// handoff to the north/east neighbor.
    public func sampleTerrain(at position: SIMD2<Float>) -> TerrainGroundSample? {
        let coordinate = CellGridManager.cellCoordinate(
            for: SIMD3<Float>(position.x, position.y, 0)
        )
        return cells[coordinate]?.terrainHeightField?.sample(at: position)
    }

    /// The stored maximum height under `position`: its resident cell's grid, or else the
    /// worldspace's coarse grid (docs/skyrim/world/dragon-landing.md#clearance-test).
    public func maxHeight(at position: SIMD2<Float>) -> Float? {
        let coordinate = CellGridManager.cellCoordinate(
            for: SIMD3<Float>(position.x, position.y, 0)
        )
        guard let heights = cells[coordinate]?.maxHeights else {
            return cells.values.lazy.compactMap(\.worldMaxHeights).first?.height(at: position)
        }
        // The game drops the fraction of the coordinate before it finds the square.
        let local = position.rounded(.towardZero)
            - SIMD2(Float(coordinate.x), Float(coordinate.y)) * CellCoordinate.cellSize
        let square = local / CellMaxHeights.squareSize
        return heights.height(
            column: Int(square.x.rounded(.down)), row: Int(square.y.rounded(.down))
        )
    }

    /// The water at a point over every resident cell, since a placed water box can
    /// cross a cell seam. The highest surface wins (docs/skyrim/physics/water-physics.md).
    public func water(at point: SIMD3<Float>) -> WaterReading? {
        residentWater.water(at: point)
    }

    /// The highest water surface over `position`, at any height.
    public func sampleWaterHeight(at position: SIMD2<Float>) -> Float? {
        water(at: SIMD3(position, Self.anyHeight))?.surface
    }

    /// Above any land, so a box's footprint alone decides.
    public static let anyHeight: Float = 1_000_000

    /// Broadphase over resident per-cell BVHs. Cross-cell capsule queries can
    /// touch both sides of a seam; each cell remains independently evictable.
    public func collisionCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        residentCollision.flatMap { $0.candidates(overlapping: bounds) }
    }

    /// The drawn models of a reference; nil for one that no resident cell built.
    public func drawnModels(of reference: FormID) -> [DrawnReference]? {
        residentDrawn.lazy.compactMap { $0[reference.rawValue] }.first
    }

    /// Trigger broadphase over resident cells, so a volume on a seam is found from either
    /// side. Cells go in (x, y) order, because script event order must be stable.
    public func triggerCandidates(overlapping bounds: ModelBounds) -> [TriggerVolume] {
        residentTriggers.flatMap { $0.candidates(overlapping: bounds) }
    }

    /// Volumes the player capsule is currently inside, over every resident
    /// cell. The per-cell narrowphase runs behind each cell's own broadphase,
    /// and cell order matches `triggerCandidates(overlapping:)`.
    public func triggerVolumes(
        intersecting capsule: PlayerCapsule,
        at feetPosition: SIMD3<Float>
    ) -> [TriggerVolume] {
        residentTriggers.flatMap { $0.volumes(intersecting: capsule, at: feetPosition) }
    }

    func triggerStats() -> TriggerVolumeStats {
        cells.values.reduce(into: TriggerVolumeStats()) {
            $0.add($1.triggerVolumes.stats)
        }
    }

    func collisionStats() -> StaticCollisionStats {
        cells.values.reduce(into: StaticCollisionStats()) {
            $0.add($1.staticCollision.stats)
        }
    }

    /// Union AABB over the resident cells' bounds — camera framing for a
    /// first composed scene. nil when no resident cell drew anything.
    public func composedBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        var result: (min: SIMD3<Float>, max: SIMD3<Float>)?
        for bounds in cells.values.compactMap(\.bounds) {
            guard let existing = result else {
                result = bounds
                continue
            }
            result = (
                min: simd_min(existing.min, bounds.min),
                max: simd_max(existing.max, bounds.max)
            )
        }
        return result
    }

    public init() {}
}

nonisolated extension CellSceneComposition {
    /// Rebuilds only the cells whose scene or detached reference set changed.
    private mutating func refreshDetachedScenes() {
        var detachedByCell: [CellCoordinate: Set<UInt32>] = [:]
        for (reference, draw) in dynamicDraws {
            detachedByCell[draw.placingCell, default: []].insert(reference)
        }
        for (coordinate, cell) in cells {
            let detached = detachedByCell[coordinate] ?? []
            if detachedScenes[coordinate]?.detached == detached {
                continue
            }
            let scene = detached.isEmpty
                ? cell.renderScene : cell.renderScene.excludingDynamicReferences(detached)
            detachedScenes[coordinate] = (detached, scene)
        }
    }
}

nonisolated extension CellSceneComposition {
    /// Which resident cell holds `key`, so a write rebuilds one cell, not all. Nil when no
    /// resident cell knows it.
    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        guard let cell = residentCellOfKey[key] else { return nil }
        return residentReferences[cell].location
    }

    /// Every resident ACHR, by `ReferenceKey` in a cell and by grid across cells, so
    /// "the nearest actor" answers the same way twice. One entry per key: the first
    /// cell in grid order wins, because the worldspace persistent CELL repeats actors.
    public func actorEntries() -> [RuntimeReferenceEntry] {
        residentActors
    }

    /// Every resident exterior cell that holds `key`, in grid order.
    public func cellCoordinates(holding key: ReferenceKey) -> [CellCoordinate] {
        zip(residentCoordinates, residentReferences)
            .filter { $0.1.references[key] != nil }
            .map(\.0)
    }

    /// One entry of `actorEntries()` by key.
    public func actorEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        residentActorsByKey[key]
    }

    /// Each resident cell's static collision, in the order `collisionCandidates` reads them.
    public var residentCollisionSets: [StaticCollisionSet] {
        residentCollision
    }
}

nonisolated extension CellSceneComposition {
    /// Runs several cell changes and rebuilds the resident indexes once, not once per
    /// change. A ring swap changes many cells in one frame.
    public mutating func batch(_ body: (inout Self) -> Void) {
        batchDepth += 1
        body(&self)
        batchDepth -= 1
        if batchDepth == 0 {
            reindexResidents()
        }
    }

    /// The first index in `indexes` holding each key.
    private static func firstCells(of indexes: [RuntimeReferenceIndex]) -> [ReferenceKey: Int] {
        var result: [ReferenceKey: Int] = [:]
        result.reserveCapacity(indexes.reduce(0) { $0 + $1.count })
        for (cell, index) in indexes.enumerated() {
            for key in index.sortedKeys() where result[key] == nil {
                result[key] = cell
            }
        }
        return result
    }

    private mutating func reindexResidents() {
        residentRevision &+= 1
        residentCollision = cells.values.map(\.staticCollision)
        residentPickVolumes = cells.values.map(\.pickVolumes)
        residentDrawn = cells.values.map(\.drawnReferences)
        residentWater = cells.values.map(\.waterVolumes)
            .filter { !$0.volumes.isEmpty || $0.isDangerousCell }
        residentActors = Self.mergedActorEntries(cells)
        residentActorsByKey = Dictionary(residentActors.map { ($0.key, $0) }) { first, _ in
            first
        }
        let sorted = cells.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
        residentCoordinates = sorted.map(\.key)
        residentTriggers = sorted.map(\.value.triggerVolumes)
        residentReferences = sorted
            .map { (location: $0.value.location, references: $0.value.references) }
        actorPlacements = ResidentActorPlacement.index(residentReferences)
        residentCellOfKey = Self.firstCells(of: residentReferences.map(\.references))
        mergedReferences = nil
    }
}
