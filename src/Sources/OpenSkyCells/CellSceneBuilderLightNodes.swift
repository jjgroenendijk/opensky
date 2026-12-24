// The node of a light's model that holds the light (docs/skyrim/formats/lighting.md).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRendering
import simd

nonisolated extension CellSceneBuilder.CellInteriorLighting {
    /// Where the light of a reference hangs: the reference's transform, with the `AttachLight`
    /// node of the `light`'s own model below it when the model has one.
    func lightPlacement(of light: LightRecord, on reference: PlacedReference) -> float4x4 {
        let root = MatrixMath.placement(
            position: reference.placement.position, rotation: reference.placement.rotation,
            scale: reference.scale
        )
        let nodes = light.details.model
            .flatMap { owner.meshes.extraData.lightNodes(forPath: $0.path) }
        return nodes.map { root * $0.light } ?? root
    }
}
