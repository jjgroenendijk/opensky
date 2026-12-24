// Distant LOD bridge split from CellSceneBuilder to keep core WRLD walk dense.

public import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyTerrain
public import OpenSkyWorldState
import simd

nonisolated extension CellSceneBuilder.CellDistantLODBuilder {
    nonisolated public func buildDistantLOD(
        worldspaceEditorID: String,
        center: CellCoordinate,
        hiddenCells: Set<CellCoordinate>,
        visibility: LODVisibilityInput? = nil,
        state: WorldStateSnapshot = .empty
    ) throws -> DistantLODScene? {
        let lodWorld = lodWorldspace(of: worldspaceEditorID)
        guard let builder = owner.distantLODBuilder else { return nil }
        if builder.objectSurface == nil {
            builder.objectSurface = objectLODSnow()
        }
        let built = try builder.build(
            worldspace: lodWorld, center: center, hiddenCells: hiddenCells,
            terrain: owner.terrainBuilder.terrainLOD.loadOrderTerrainLOD(lodWorldspace: lodWorld),
            distanceMultiplier: distantLODMultiplier(of: worldspaceEditorID),
            visibility: visibility
        )
        // Generated blocks keep the land textures' own brightness, so they take the Creation
        // Kit's brightening in the shader; vanilla blocks already hold it.
        let lod = built.with(
            terrainLODBrightness: built.generatedTerrainBlockCount > 0
                ? owner.terrainBuilder.terrainLOD.terrainLODBrightness(lodWorldspace: lodWorld)
                : .identity
        )
        let water = builder.area(worldspace: lodWorld).map {
            distantWater(
                worldspace: worldspaceEditorID, area: $0, hiddenCells: hiddenCells,
                unseenCells: lod.unseenWaterCells
            )
        } ?? []
        let withWater = water.isEmpty ? lod : lod.adding(water: water)
        let largeReferences = owner.referenceBuilder.largeReferences.largeReferencePlacements(
            worldspaceEditorID: worldspaceEditorID, cells: lod.largeReferenceCells, state: state
        )
        let fullLOD = owner.referenceBuilder.largeReferences.fullLODPlacements(
            worldspaceEditorID: worldspaceEditorID, loadedCells: hiddenCells, state: state
        )
        let temporaryFullLOD = owner.referenceBuilder.largeReferences.temporaryFullLODPlacements(
            worldspaceEditorID: worldspaceEditorID, loadedCells: hiddenCells, state: state
        )
        return withWater.adding(largeReferences: largeReferences.placements, assets: CellAssets())
            .adding(
                fullLODReferences: fullLOD.placements + temporaryFullLOD.placements,
                assets: owner.assembler.renderParts.drainTouchedAssets()
            )
            .watching(
                largeReferences.watchedObjectIDs
                    .union(fullLOD.watchedObjectIDs)
                    .union(temporaryFullLOD.watchedObjectIDs)
            )
    }

    /// The world map's LOD of `worldspaceEditorID`: its whole area at the locked levels, with
    /// its distant water unless it is a small world (docs/skyrim/ui/world-map.md#world-map).
    nonisolated public func buildMapLOD(worldspaceEditorID: String) throws -> DistantLODScene? {
        let lodWorld = lodWorldspace(of: worldspaceEditorID)
        guard let builder = owner.distantLODBuilder else { return nil }
        let built = try builder.buildLocked(
            worldspace: lodWorld,
            terrain: owner.terrainBuilder.terrainLOD.loadOrderTerrainLOD(lodWorldspace: lodWorld)
        )
        let lod = built.with(
            terrainLODBrightness: built.generatedTerrainBlockCount > 0
                ? owner.terrainBuilder.terrainLOD.terrainLODBrightness(lodWorldspace: lodWorld)
                : .identity
        )
        let small = owner.waterBuilder.worldspaceIndexBuildingIfNeeded().values
            .first { $0.editorID == worldspaceEditorID }?.flags.contains(.smallWorld) == true
        let water = small ? [] : builder.area(worldspace: lodWorld).map {
            distantWater(worldspace: worldspaceEditorID, area: $0, hiddenCells: [])
        } ?? []
        return water.isEmpty ? lod : lod.adding(water: water)
    }

    /// The worldspace's `NAMA`, 1 when it has none.
    nonisolated func distantLODMultiplier(of editorID: String) -> Float {
        owner.waterBuilder.worldspaceIndexBuildingIfNeeded().values
            .first(where: { $0.editorID == editorID })?.details.distantLODMultiplier ?? 1
    }

    /// A child worldspace with the `PNAM` LOD flag draws its parent's LOD files,
    /// as WhiterunWorld draws Tamriel's.
    nonisolated func lodWorldspace(of editorID: String) -> String {
        let worlds = owner.waterBuilder.worldspaceIndexBuildingIfNeeded()
        guard let world = worlds.values.first(where: { $0.editorID == editorID }) else {
            return editorID
        }
        return world.source(of: .useLODData, in: worlds).editorID ?? editorID
    }

    /// One draw for the water past the loaded cells, at the `WRLD` LOD water height (`NAM4`),
    /// unless
    /// the worldspace sets "no LOD water" (docs/skyrim/formats/water.md).
    nonisolated func distantWater(
        worldspace editorID: String,
        area: LODWaterLayout.Rectangle,
        hiddenCells: Set<CellCoordinate>,
        unseenCells: Set<CellCoordinate> = []
    ) -> [WaterDrawItem] {
        let worlds = owner.waterBuilder.worldspaceIndexBuildingIfNeeded()
        guard
            let world = worlds.values.first(where: { $0.editorID == editorID }),
            !world.flags.contains(.noLODWater)
        else { return [] }
        let source = world.source(of: .useLODData, in: worlds).details
        let worldWater = owner.waterBuilder.resolvedWorldWater(for: world)
        guard let height = source.lodWaterHeight ?? worldWater.height, height.isFinite else {
            return []
        }
        // The LOD water type falls back to DefaultWater, not the cell water type.
        let look = owner.waterBuilder
            .resolvedWaterLook(for: source.lodWater ?? WaterType.defaultFormID)
        let cubeMap = owner.waterBuilder.environmentMap(cell: nil, worldspace: world)
        let rectangles = LODWaterLayout.rectangles(
            area: area, hidden: hiddenCells, unseen: unseenCells
        )
        guard
            let plane = WaterMeshBuilder.plane(over: rectangles, from: area.origin),
            let mesh = attempt({ try owner.meshes.renderMesh(plane.mesh) })
        else { return [] }
        let cell = TerrainMeshBuilder.cellSize
        let transform = MatrixMath.translation(
            SIMD3(Float(area.origin.x) * cell, Float(area.origin.y) * cell, height)
        )
        var item = WaterDrawItem(
            mesh: mesh, modelMatrix: transform, look: look,
            bounds: plane.bounds.transformed(by: transform)
        )
        item.environmentMap = cubeMap
        item.isDistant = true
        return [item]
    }
}
