// The model of a placed light, and the lights the game puts out itself
// (docs/skyrim/formats/lighting.md#the-model-of-a-placed-light).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import OpenSkyRendering
import simd

nonisolated extension ResolvedBase {
    init(light: LightRecord) {
        self.init(
            formID: light.formID,
            recordType: "LIGH",
            modelPath: light.details.model?.path,
            isEditorMarker: false,
            alternateTextures: light.details.model?.alternateTextures ?? [],
            isNavmeshObstacle: false,
            neverFades: light.neverFades,
            onlyFadesIn: light.onlyFadesIn,
            fadesAsItem: light.flags.contains(.canBeCarried)
        )
    }
}

nonisolated extension CellSceneBuilder.CellInteriorLighting {
    /// The references of `resolved` with the lights off that the game puts out: one made during
    /// play that is off by default, and one with a filled add-on node below the water surface.
    func puttingOutLights(
        in resolved: EffectiveReferences, water: WaterVolumeSet
    ) -> [PlacedReference] {
        let lights = lightIndexBuildingIfNeeded()
        return resolved.references.map { reference in
            guard let light = lights[reference.base.rawValue] else { return reference }
            var reference = reference
            reference.lightIsOff = reference.lightIsOff
                || reference.isMadeDuringPlay && !light.shinesWhenPlaced
                || isDrowned(reference, light: light, water: water)
            return reference
        }
    }

    private func isDrowned(
        _ reference: PlacedReference, light: LightRecord, water: WaterVolumeSet
    ) -> Bool {
        let position = reference.placement.position
        guard
            let surface = [water].water(at: position)?.surface, position.z < surface,
            let model = light.details.model
        else { return false }
        let addOns = owner.objectBuilder.addOnModelIndexBuildingIfNeeded()
        return owner.meshes.extraData.addOnNodes(forPath: model.path)
            .contains { addOns[$0.index] != nil }
    }
}
