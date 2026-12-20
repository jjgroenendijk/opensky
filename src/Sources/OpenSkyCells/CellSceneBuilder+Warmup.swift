// Asks the disk for the files of cells the streamer will build next, so their reads
// overlap the build before them (docs/skyrim/world/cell-streaming.md#warm-up). Only hints:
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
        WarmupPlanner(owner: self).plan(for: coordinates, worldspaceEditorID: worldspaceEditorID)
    }

    /// Works out the files of `coordinates` and asks the disk for them on the warm-up
    /// reader's queue, so the build thread does not wait for the reads. Returns the plan.
    @discardableResult
    public func warmUp(
        cells coordinates: [CellCoordinate], worldspaceEditorID: String
    ) -> CellWarmupPlan {
        guard LoadOptimisations.isOn(.textureWarmup), !coordinates.isEmpty, let files = fileSystem
        else { return CellWarmupPlan() }
        let plan = loadPhases.measure(.warmup) {
            loadPhases.measure(.resourceIndex) { files.buildResourceIndexIfNeeded() }
            return warmupPlan(for: coordinates, worldspaceEditorID: worldspaceEditorID)
        }
        warmupReader.read(
            plan, files: files, meshCache: meshes.assetCache, textureCache: textures.assetCache
        )
        return plan
    }

    /// Starts the add-on model index for the texture warmup, or returns it once built.
    func addOnWarmupModelsBuildingIfNeeded() -> [UInt32: ModelData] {
        WarmupPlanner(owner: self).addOnModelsBuildingIfNeeded()
    }

    /// Reads the cells' records to find the files a warm-up asks for.
    nonisolated struct WarmupPlanner {
        let owner: CellSceneBuilder

        func plan(
            for coordinates: [CellCoordinate], worldspaceEditorID: String
        ) -> CellWarmupPlan {
            guard let files = owner.fileSystem else { return CellWarmupPlan() }
            let statIndex = owner.modelIndex.statIndexBuildingIfNeeded()
            let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
            var models: [ModelData] = []
            for coordinate in coordinates {
                guard let source = attempt({ try owner.modelIndex.exteriorBuildSource(
                    worldspaceEditorID: worldspaceEditorID, gridX: coordinate.x, gridY: coordinate.y
                ) }) else { continue }
                var counts = BuildCounts()
                for collected in owner.referenceBuilder.collectTaggedReferences(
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
                models += grassModels(of: source.cell)
            }
            return CellWarmupPlan(
                models: models,
                textureSets: owner.modelIndex.textureSetIndexBuildingIfNeeded(),
                addOns: addOnModelsBuildingIfNeeded(),
                archivePath: files.archivePath(for:)
            )
        }

        /// The models of every grass the cell's land textures list, whose `MODT` textures the
        /// game loads when the land is queued (docs/skyrim/formats/grass.md).
        func grassModels(of cell: FoundCell) -> [ModelData] {
            guard let land = owner.terrainBuilder.landRecord(in: cell) else { return [] }
            let textures = owner.terrainBuilder.grass.landTextureIndexBuildingIfNeeded()
            let grasses = owner.terrainBuilder.grass.grassIndexBuildingIfNeeded()
            let used = land.baseTextures.map(\.texture.rawValue) + land.layers
                .map(\.texture.rawValue)
            var seen = Set<UInt32>()
            return used.flatMap { textures[$0]?.grasses ?? [] }.compactMap { grass -> ModelData? in
                guard seen.insert(grass.rawValue).inserted else { return nil }
                return grasses[grass.rawValue]?.model
            }
        }

        /// `ADDN` models by `DATA` index, without the always-loaded nodes the game loads
        /// once per session.
        func addOnModelsBuildingIfNeeded() -> [UInt32: ModelData] {
            if let models = owner.caches.addOnWarmupModels {
                return models
            }
            let records = owner.recordIndex
                .loadOrderRecords(of: "ADDN") { record, _ in try AddonNode(record: record) }
            let models = AddonNodeTable.slots(of: records.sorted { $0.key < $1.key }.map(\.value))
                .compactMapValues { node in
                    node.isAlwaysLoaded ? nil : node.model
                }
            owner.caches.addOnWarmupModels = models
            return models
        }
    }
}
