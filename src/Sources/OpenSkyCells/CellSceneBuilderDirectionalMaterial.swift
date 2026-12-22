// A static's directional material (STAT DNAM): its MATO record, and the look saved in the
// MATO's DNAM, as a surface override (docs/skyrim/rendering/surface-shading.md).

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData

/// Where a directional material lies, and the saved look of an overlay; a single-pass
/// material has none.
nonisolated struct DirectionalLook: Equatable {
    var projected: ProjectedMaterial
    var overlay: Material?
}

/// The `MATO` records, and each directional material once resolved.
nonisolated struct DirectionalMaterialCache {
    var index: [UInt32: MaterialObject]?
    var resolved: [String: DirectionalLook?] = [:]
}

nonisolated extension CellSceneBuilder.CellObjectBuilder {
    /// The base's MODS textures, with its directional material laid over them.
    nonisolated public func surface(for base: ResolvedBase) -> ModelSurfaceOverride {
        let alternates = owner.modelIndex.surface(for: base.alternateTextures)
        guard let look = base.directionalMaterial.flatMap(directionalLook(for:)) else {
            return alternates
        }
        var surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, shapes: alternates.shapes,
            projected: look.projected
        )
        surface.overlay = look.overlay
        return surface
    }

    /// Nil when the `MATO` is missing or has no `DATA`.
    nonisolated func directionalLook(
        for directional: StaticObject.DirectionalMaterial
    ) -> DirectionalLook? {
        guard let id = directional.material else { return nil }
        let key = "\(id.rawValue):\(directional.maxAngle)"
        if let known = owner.caches.directionalMaterials.resolved[key] {
            return known
        }
        let index = owner.caches.directionalMaterials.index ?? owner.recordIndex
            .loadOrderRecords(of: "MATO") { record, _ in
                try MaterialObject(record: record)
            }
        owner.caches.directionalMaterials.index = index
        let look = index[id.rawValue].flatMap {
            Self.directionalLook($0, maxAngle: directional.maxAngle)
        }
        owner.caches.directionalMaterials.resolved[key] = .some(look)
        return look
    }

    /// Nil without `DATA`, and for an overlay that saved no lighting shader property: the
    /// static then draws as it is.
    nonisolated static func directionalLook(
        _ object: MaterialObject, maxAngle: Float
    ) -> DirectionalLook? {
        guard let properties = object.properties else { return nil }
        guard properties.isSinglePass != true else {
            return DirectionalLook(
                projected: projectedMaterial(properties, maxAngle: maxAngle, overlayTexture: nil)
            )
        }
        guard let saved = attempt({ try NIFSavedLighting.last(in: object.propertyData) })
        else { return nil }
        return DirectionalLook(
            projected: projectedMaterial(
                properties, maxAngle: maxAngle, overlayTexture: saved.material.diffuseTexture
            ),
            overlay: saved.material
        )
    }

    /// A single-pass material lies on faces that point up; an overlay on faces that point
    /// against its projection vector, with its saved texture.
    nonisolated static func projectedMaterial(
        _ properties: MaterialObject.Properties,
        maxAngle: Float,
        overlayTexture: String?
    ) -> ProjectedMaterial {
        let singlePass = properties.isSinglePass ?? false
        return ProjectedMaterial(
            diffuseTexture: singlePass ? projectedDiffusePath : overlayTexture,
            noiseTexture: projectedNoisePath,
            direction: singlePass ? SIMD3(0, 0, 1) : -properties.projectionVector,
            maxAngle: maxAngle,
            falloffScale: properties.falloffScale,
            falloffBias: properties.falloffBias,
            noiseUVScale: properties.noiseUVScale,
            materialUVScale: properties.materialUVScale,
            singlePassColor: properties.singlePassColor ?? SIMD3(1, 1, 1),
            singlePass: singlePass,
            isSnow: properties.isSnow ?? false,
            normalDampener: properties.normalDampener ?? 1
        )
    }

    /// A single-pass material draws these shared maps, projected straight down
    /// (docs/skyrim/rendering/surface-shading.md).
    nonisolated static let projectedDiffusePath = "textures\\effects\\projecteddiffuse.dds"
    nonisolated static let projectedNoisePath = "textures\\effects\\projectednoise.dds"
}
