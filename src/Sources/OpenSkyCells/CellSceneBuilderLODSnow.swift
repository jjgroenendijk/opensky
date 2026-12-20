// The projected snow and ash of object LOD: its `objsnow` and `objash` shapes take the
// single-pass colour of their materials (docs/skyrim/rendering/lod-shading.md#projected-lod-snow).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM

nonisolated extension CellSceneBuilder.CellDistantLODBuilder {
    /// The `[Display]` INI thresholds, in degrees from straight up.
    static let lodSnowThreshold: Float = 100
    static let hdLODSnowThreshold: Float = 87

    /// The snow and ash shapes' override; empty when the load order has none of the materials.
    func objectLODSnow() -> ModelSurfaceOverride {
        let index = owner.caches.directionalMaterials.index ?? owner.recordIndex
            .loadOrderRecords(of: "MATO") { record, _ in
                try MaterialObject(record: record)
            }
        owner.caches.directionalMaterials.index = index
        let records = owner.recordIndex.loadOrderRecords(of: "DOBJ") { record, _ in
            try DefaultObjects(record: record)
        }
        let defaults = Self.lodMaterialDefaults(records)
        var surface = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        surface.shapeProjections = Self.lodMaterialShapes(defaults).compactMap { shape in
            shape.material.flatMap { index[$0.rawValue]?.properties }.map {
                ModelSurfaceOverride.ShapeProjection(
                    name: shape.name, projected: Self.lodSnow($0, threshold: shape.threshold)
                )
            }
        }
        return surface
    }

    /// The `SLDM`, `SLHD`, `ALDM`, and `ALHD` default objects, the last plugin's winning.
    static func lodMaterialDefaults(_ records: [UInt32: DefaultObjects]) -> [String: FormID] {
        var objects: [String: FormID] = [:]
        for record in records.values {
            for tag in ["SLDM", "SLHD", "ALDM", "ALHD"] {
                if let object = record.entry(tag: tag)?.object, !object.isNull {
                    objects[tag] = object
                }
            }
        }
        return objects
    }

    /// Each LOD shape name with its material and threshold. Without both ash materials the
    /// ash shapes take the snow ones (docs/skyrim/rendering/lod-shading.md#projected-lod-snow).
    static func lodMaterialShapes(_ defaults: [String: FormID]) -> [LODMaterialShape] {
        let hasAsh = defaults["ALDM"] != nil && defaults["ALHD"] != nil
        return [
            LODMaterialShape(
                name: "objsnow",
                material: defaults["SLDM"],
                threshold: lodSnowThreshold
            ),
            LODMaterialShape(
                name: "objsnowHD", material: defaults["SLHD"], threshold: hdLODSnowThreshold
            ),
            LODMaterialShape(
                name: "objash", material: defaults[hasAsh ? "ALDM" : "SLDM"],
                threshold: lodSnowThreshold
            ),
            LODMaterialShape(
                name: "objashHD", material: defaults[hasAsh ? "ALHD" : "SLHD"],
                threshold: hdLODSnowThreshold
            )
        ]
    }

    /// Where `N . up x vertex alpha - cos(threshold) - falloff scale x noise` is above 0 the
    /// albedo is the material's colour. No falloff bias, and no snow shading on LOD.
    static func lodSnow(
        _ properties: MaterialObject.Properties,
        threshold: Float
    ) -> ProjectedMaterial {
        let open = 1 - cos(threshold * .pi / 180)
        return ProjectedMaterial(
            diffuseTexture: nil,
            noiseTexture: CellSceneBuilder.CellObjectBuilder.projectedNoisePath,
            direction: SIMD3(0, 0, 1),
            maxAngle: threshold,
            falloffScale: properties.falloffScale / open,
            falloffBias: 0,
            noiseUVScale: properties.noiseUVScale,
            materialUVScale: properties.materialUVScale,
            singlePassColor: properties.singlePassColor ?? SIMD3(1, 1, 1),
            singlePass: true,
            isSnow: false
        )
    }
}

/// One object LOD shape name with its projected material and threshold in degrees.
nonisolated struct LODMaterialShape: Equatable {
    let name: String
    let material: FormID?
    let threshold: Float
}
