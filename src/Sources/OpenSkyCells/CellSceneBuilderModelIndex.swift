// Cached STAT/ModelBase indexes and the exterior build-source lookup.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics

nonisolated public struct ExteriorBuildSource: Sendable {
    public let world: FoundWorld
    public let cell: FoundCell
}

nonisolated extension CellSceneBuilder.CellModelIndex {
    nonisolated public func exteriorBuildSource(
        worldspaceEditorID: String,
        gridX: Int32,
        gridY: Int32
    ) throws -> ExteriorBuildSource {
        let world = try owner.records.worldChildrenGroup(
            editorID: worldspaceEditorID,
            localized: owner.pluginLocalized
        )
        guard
            let found = owner.recordIndex.findCell(
                in: world,
                gridX: gridX,
                gridY: gridY,
                localized: owner.pluginLocalized
            ),
            let cell = owner.recordIndex.loadOrderCell(formID: FormID(found.formID), base: found)
        else {
            throw CellSceneError.cellNotFound(
                worldspaceEditorID: worldspaceEditorID,
                gridX: gridX,
                gridY: gridY
            )
        }
        return ExteriorBuildSource(world: world, cell: cell)
    }

    /// Keyed in the load-order space, like the references that place them.
    nonisolated public func statIndexBuildingIfNeeded() -> [UInt32: StaticObject] {
        if let statIndex = owner.caches.statIndex {
            return statIndex
        }
        let index = owner.recordIndex
            .loadOrderRecords(of: "STAT") { record, _ in try StaticObject(record: record) }
        owner.caches.statIndex = index
        return index
    }

    /// TXST by FormID, for the MODS texture sets of placed models.
    nonisolated public func textureSetIndexBuildingIfNeeded() -> [UInt32: TextureSet] {
        if let textureSetIndex = owner.caches.textureSetIndex {
            return textureSetIndex
        }
        let index = owner.recordIndex
            .loadOrderRecords(of: "TXST") { record, _ in try TextureSet(record: record) }
        owner.caches.textureSetIndex = index
        return index
    }

    /// MODS entries as per-shape textures. An entry whose TXST is missing keeps
    /// the shape's own textures.
    nonisolated public func surface(
        for alternates: [ModelData.AlternateTexture]
    ) -> ModelSurfaceOverride {
        guard !alternates.isEmpty else {
            return ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        }
        let sets = textureSetIndexBuildingIfNeeded()
        let shapes = alternates.compactMap { alternate in
            sets[alternate.textureSet.rawValue].map { set in
                ModelSurfaceOverride.ShapeTextures(
                    shapeName: alternate.shapeName,
                    diffuseTexture: set.diffusePath.flatMap(NIFShaderTextureSet.vfsKey(for:)),
                    normalTexture: set.normalPath.flatMap(NIFShaderTextureSet.vfsKey(for:))
                )
            }
        }
        return ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, shapes: shapes
        )
    }

    /// One cached index spans the six model-base top groups.
    nonisolated public func modelBaseIndexBuildingIfNeeded() -> [UInt32: ModelBase] {
        if let modelBaseIndex = owner.caches.modelBaseIndex {
            return modelBaseIndex
        }
        var index: [UInt32: ModelBase] = [:]
        for type in ModelBase.supportedTypes {
            index.merge(owner.recordIndex.loadOrderRecords(of: type) { record, localized in
                try ModelBase(record: record, localized: localized)
            }) { _, later in later }
        }
        for (formID, base) in index {
            guard
                let template = base.details.armorTemplate,
                let source = index[template.rawValue]
            else { continue }
            index[formID] = base.inheritingModels(from: source)
        }
        owner.caches.modelBaseIndex = index
        return index
    }

    nonisolated func otherBaseScriptsBuildingIfNeeded() -> [UInt32: [AttachedScript]] {
        if let scripts = owner.caches.otherBaseScripts {
            return scripts
        }
        var index: [UInt32: [AttachedScript]] = [:]
        for type in ScriptData.otherScriptedBaseTypes {
            index.merge(owner.recordIndex.loadOrderRecords(of: type) { record, _ in
                try RecordFields.scripts(of: record)
            }.filter { !$0.value.isEmpty }) { _, later in later }
        }
        owner.caches.otherBaseScripts = index
        return index
    }

    /// A plugin without MATT gets an empty index, so it is not rebuilt per cell.
    nonisolated public func materialTypeIndexBuildingIfNeeded() -> MaterialTypeIndex {
        if let materialTypeIndex = owner.materialTypeIndex {
            return materialTypeIndex
        }
        let loadOrder = owner.recordIndex.loadOrderIndexBuildingIfNeeded().loadOrder
        let index = owner.loadPhases
            .measure(.recordIndex) { MaterialTypeIndex(loadOrder: loadOrder) }
        owner.materialTypeIndex = index
        return index
    }

    nonisolated func collisionLayerRolesBuildingIfNeeded() -> CollisionLayerRoles {
        if let roles = owner.collisionLayerRoles {
            return roles
        }
        let loadOrder = owner.recordIndex.loadOrderIndexBuildingIfNeeded().loadOrder
        let roles = owner.loadPhases
            .measure(.recordIndex) { CollisionLayerRoles(loadOrder: loadOrder) }
        owner.collisionLayerRoles = roles
        return roles
    }

    nonisolated public func resolveBase(
        formID: UInt32,
        statIndex: [UInt32: StaticObject],
        modelBaseIndex: [UInt32: ModelBase]
    ) -> ResolvedBase? {
        if let stat = statIndex[formID] {
            return ResolvedBase(
                formID: stat.formID,
                recordType: "STAT",
                modelPath: stat.modelPath,
                isEditorMarker: stat.isEditorMarker,
                alternateTextures: stat.model?.alternateTextures ?? [],
                directionalMaterial: stat.directionalMaterial,
                isNavmeshObstacle: stat.isNavmeshObstacle,
                neverFades: stat.neverFades,
                onlyFadesIn: stat.onlyFadesIn
            )
        }
        if let base = modelBaseIndex[formID] {
            return ResolvedBase(
                formID: base.formID,
                recordType: base.recordType,
                modelPath: base.modelPath,
                isEditorMarker: base.isEditorMarker,
                alternateTextures: base.details.model?.alternateTextures ?? [],
                treeData: base.details.treeData,
                isNavmeshObstacle: base.isNavmeshObstacle,
                femaleModelPath: base.femaleModelPath,
                neverFades: base.neverFades,
                onlyFadesIn: base.onlyFadesIn
            )
        }
        return owner.interiorLighting.lightIndexBuildingIfNeeded()[formID]
            .map(ResolvedBase.init(light:))
    }
}
