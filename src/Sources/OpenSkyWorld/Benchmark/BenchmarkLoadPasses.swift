// The cold and warm load of the tour's first scene, off the main actor. A new
// builder with empty caches builds the scene's cells twice: once cold, then
// again with its caches full. The live streamer is not touched.

import Foundation
public import Metal
public import OpenSkyAssetCache
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTerrain
public import OpenSkyWorldInterface

nonisolated public struct BenchmarkLoadInputs: Sendable {
    public let root: GameDataRoot
    public let device: any MTLDevice
    public let terrainLOD: TerrainLODConfigurationStore
    public let decodesInParallel: Bool
    /// Nil reads only the archives, the load before the cache is built.
    public let assetCache: AssetCacheReader?

    public init(
        root: GameDataRoot,
        device: any MTLDevice,
        terrainLOD: TerrainLODConfigurationStore,
        decodesInParallel: Bool = true,
        assetCache: AssetCacheReader? = nil
    ) {
        self.root = root
        self.device = device
        self.terrainLOD = terrainLOD
        self.decodesInParallel = decodesInParallel
        self.assetCache = assetCache
    }
}

nonisolated public enum BenchmarkLoadPasses {
    /// The setup opens the load order and the archives anew, so the cold pass shares no cache.
    /// An exterior builds the 3 by 3 block around its origin and the distant LOD around it.
    @concurrent
    public static func run(
        place: BenchmarkPlace, inputs: BenchmarkLoadInputs
    ) async throws -> (cold: BenchmarkLoadPass, warm: BenchmarkLoadPass) {
        let recorder = LoadPhaseRecorder()
        let started = Stopwatch()
        let loadOrder = try ActiveLoadOrder.open(root: inputs.root)
        let builder = try ColdCellBuilder.makeBuilder(
            data: (loadOrder, VirtualFileSystem(root: inputs.root)),
            device: inputs.device,
            recorder: recorder, terrainLOD: inputs.terrainLOD
        )
        builder.decodesInParallel = inputs.decodesInParallel
        if let cache = inputs.assetCache {
            builder.textures.assetCache = cache
            builder.meshes.assetCache = cache
            builder.collisionModels?.assetCache = cache
            builder.formIDIndexStore = RecordIndexCacheFolder(cacheRoot: cache.store.root)
        }
        if LoadOptimisations.isOn(.prebuildIndexes) {
            builder.prepareIndexes(worldspace: place.worldspace)
        }
        let setupMS = milliseconds(since: started)
        let coldCells = pass(place: place, builder: builder, plugins: loadOrder.plugins)
        let coldMS = milliseconds(since: started)
        let cold = BenchmarkLoadPass(
            totalMS: coldMS, setupMS: setupMS,
            phases: recorder.snapshot().completed(totalMS: coldMS), cells: coldCells.loads,
            warmedFiles: coldCells.warmedFiles
        )
        recorder.reset()
        let warmStart = Stopwatch()
        let warmCells = pass(place: place, builder: builder, plugins: loadOrder.plugins)
        let warmMS = milliseconds(since: warmStart)
        let warm = BenchmarkLoadPass(
            totalMS: warmMS, setupMS: 0,
            phases: recorder.snapshot().completed(totalMS: warmMS), cells: warmCells.loads,
            warmedFiles: warmCells.warmedFiles
        )
        return (cold, warm)
    }

    static func block(around x: Float, _ y: Float) -> [CellCoordinate] {
        let center = CellCoordinate(containing: SIMD3(x, y, 0))
        return (-1 ... 1).flatMap { dy in
            (-1 ... 1).map { dx in CellCoordinate(x: center.x + dx, y: center.y + dy) }
        }
    }

    /// Before each exterior build, the next two cells are warmed up once, as the streamer
    /// does (docs/skyrim/world/cell-streaming.md#warm-up).
    private static func pass(
        place: BenchmarkPlace, builder: CellSceneBuilder, plugins: LoadOrderPlugins
    ) -> (loads: [BenchmarkCellLoad], warmedFiles: Int) {
        switch place {
        case let .exterior(worldspace, x, y):
            let cells = block(around: x, y)
            var warmed = Set<CellCoordinate>()
            var warmedFiles = 0
            var loads = cells.enumerated().map { index, cell in
                timed("\(worldspace) (\(cell.x),\(cell.y))") {
                    let upcoming = cells.dropFirst(index + 1).prefix(2)
                        .filter { warmed.insert($0).inserted }
                    warmedFiles += builder.warmUp(cells: upcoming, worldspaceEditorID: worldspace)
                        .fileCount
                    try builder.textures.batchLoads {
                        _ = try builder.buildScene(
                            worldspaceEditorID: worldspace, gridX: cell.x, gridY: cell.y
                        )
                    }
                }
            }
            loads.append(timed("distant LOD") {
                try builder.textures.batchLoads {
                    _ = try builder.terrainBuilder.distantLOD.buildDistantLOD(
                        worldspaceEditorID: worldspace,
                        center: CellCoordinate(containing: SIMD3(x, y, 0)),
                        hiddenCells: Set(cells)
                    )
                }
            })
            return (loads, warmedFiles)
        case let .interior(cell):
            return ([timed("interior \(cell)") {
                guard
                    case let .interior(formID, _)? = CellDirectory.find(
                        editorID: cell, in: plugins
                    )
                else {
                    throw BenchmarkLoadPassError.noInterior(cell)
                }
                try builder.textures.batchLoads {
                    _ = try builder.interiorBuilder.buildInteriorScene(cellFormID: formID)
                }
            }], 0)
        }
    }

    private static func timed(_ label: String, _ build: () throws -> Void) -> BenchmarkCellLoad {
        let started = Stopwatch()
        do {
            try build()
            return BenchmarkCellLoad(label: label, totalMS: milliseconds(since: started))
        } catch {
            return BenchmarkCellLoad(
                label: label, totalMS: milliseconds(since: started),
                error: String(describing: error)
            )
        }
    }

    static func milliseconds(since started: Stopwatch) -> Double {
        started.milliseconds
    }
}

nonisolated extension BenchmarkPlace {
    /// The exterior's worldspace; nil for an interior.
    var worldspace: String? {
        guard case let .exterior(worldspace, _, _) = self else { return nil }
        return worldspace
    }
}

nonisolated enum BenchmarkLoadPassError: Error, CustomStringConvertible {
    case noInterior(String)

    var description: String {
        switch self {
        case let .noInterior(cell): "no interior cell '\(cell)' in the load order"
        }
    }
}
