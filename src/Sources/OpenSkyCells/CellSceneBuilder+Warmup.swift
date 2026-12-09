// Asks the disk for the files of cells the streamer will build next, so their reads
// overlap the build before them (docs/engine/cell-streaming.md#warm-up). Only hints:
// no library cache or GPU resource changes, so a build's result stays the same.

import Foundation
import OpenSkyAssetCache
public import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import OpenSkyRenderResources

nonisolated extension CellSceneBuilder {
    /// The files `warmUp` asks for, for each exterior cell that has a `CELL` record.
    public func warmupPlan(
        for coordinates: [CellCoordinate], worldspaceEditorID: String
    ) -> CellWarmupPlan {
        guard let files = fileSystem else { return CellWarmupPlan() }
        let statIndex = modelIndex.statIndexBuildingIfNeeded()
        let modelBaseIndex = modelIndex.modelBaseIndexBuildingIfNeeded()
        var models: [ModelData] = []
        for coordinate in coordinates {
            guard let source = attempt({ try modelIndex.exteriorBuildSource(
                worldspaceEditorID: worldspaceEditorID, gridX: coordinate.x, gridY: coordinate.y
            ) }) else { continue }
            var counts = BuildCounts()
            for collected in referenceBuilder.collectTaggedReferences(
                in: source.cell,
                counts: &counts
            ) {
                let base = collected.reference.base.rawValue
                if let stat = statIndex[base], !stat.isEditorMarker, let model = stat.model {
                    models.append(model)
                } else if
                    let other = modelBaseIndex[base], !other.isEditorMarker,
                    let model = other.details.model
                {
                    models.append(model)
                }
            }
        }
        return CellWarmupPlan(
            models: models,
            textureSets: modelIndex.textureSetIndexBuildingIfNeeded(),
            addOns: addOnWarmupModelsBuildingIfNeeded(),
            archivePath: files.archivePath(for:)
        )
    }

    /// Starts reading the meshes and textures of `coordinates` into the page cache and
    /// returns at once. A file with a cache entry reads the entry instead.
    public func warmUp(cells coordinates: [CellCoordinate], worldspaceEditorID: String) {
        guard LoadOptimisations.isOn(.textureWarmup), !coordinates.isEmpty, let files = fileSystem
        else { return }
        let plan = warmupPlan(for: coordinates, worldspaceEditorID: worldspaceEditorID)
        for path in plan.meshes {
            Self.warmUp(path, kind: .mesh, cache: meshes.assetCache, files: files)
        }
        for path in plan.textures {
            Self.warmUp(path, kind: .texture, cache: textures.assetCache, files: files)
        }
    }

    private static func warmUp(
        _ path: String, kind: AssetCacheKind, cache: AssetCacheReader?, files: any GameFileSource
    ) {
        if
            let entry = cache?.entryURL(forPath: path, kind: kind),
            FileReadAhead.start(entry, when: .textureWarmup)
        {
            return
        }
        files.warmUp(path: path)
    }

    /// `ADDN` models by `DATA` index, without the always-loaded nodes the game loads
    /// once per session.
    func addOnWarmupModelsBuildingIfNeeded() -> [UInt32: ModelData] {
        if let models = caches.addOnWarmupModels {
            return models
        }
        let records = recordIndex
            .loadOrderRecords(of: "ADDN") { record, _ in try AddonNode(record: record) }
        var models: [UInt32: ModelData] = [:]
        for node in records.values.sorted(by: { $0.formID.rawValue < $1.formID.rawValue }) {
            guard
                let index = node.nodeIndex, let model = node.model,
                (node.flags ?? 0) & AddonNode.alwaysLoadedFlag == 0
            else { continue }
            models[index] = models[index] ?? model
        }
        caches.addOnWarmupModels = models
        return models
    }
}
