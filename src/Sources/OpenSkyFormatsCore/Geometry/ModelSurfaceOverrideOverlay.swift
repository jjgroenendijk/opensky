// The second pass of an overlay directional material: each shape again, with the look the
// `MATO` saved (docs/skyrim/rendering/surface-shading.md#directional-materials).

nonisolated extension ModelSurfaceOverride {
    /// Adds one mesh for each shape that takes the overlay. The shapes with one material
    /// share one overlay material.
    func layOverlay(over meshes: inout [Mesh], materials: inout [Material]) {
        guard let overlay, let projected else { return }
        var slots: [Int: Int] = [:]
        for mesh in meshes where materials.indices.contains(mesh.materialSlot) {
            let base = materials[mesh.materialSlot]
            guard Self.takesOverlay(base) else { continue }
            let slot = slots[mesh.materialSlot] ?? materials.count
            if slot == materials.count {
                materials.append(Self.overlayPass(overlay, over: base, projected: projected))
                slots[mesh.materialSlot] = slot
            }
            meshes.append(Self.mesh(mesh, colors: mesh.colors, materialSlot: slot))
        }
    }

    /// A shape that is blended, alpha tested, or already a decal takes no overlay.
    private static func takesOverlay(_ base: Material) -> Bool {
        base.effect == nil && !base.waterSurface && !base.alphaBlend && base.additiveBlend == nil
            && base.alphaTestThreshold == nil && !base.drawState.decal
    }

    /// The saved look with the normal map of the shape below, at that shape's coordinates.
    private static func overlayPass(
        _ overlay: Material, over base: Material, projected: ProjectedMaterial
    ) -> Material {
        var shading = overlay.shading
        shading.projected = projected
        // The space the normals are in belongs to the normal map.
        shading.terms.remove(.modelSpaceNormals)
        if base.shading.terms.contains(.modelSpaceNormals) {
            shading.terms.insert(.modelSpaceNormals)
        }
        // The pass lies on the shape, so it is pulled toward the eye as a decal is.
        var drawState = overlay.drawState
        drawState.decal = true
        drawState.neverFades = true
        drawState.depthTest = true
        drawState.depthWrite = true
        drawState.castsShadows = false
        drawState.windWeighted = base.drawState.windWeighted
        return Material(
            diffuseTexture: overlay.diffuseTexture, normalTexture: base.normalTexture,
            uvOffset: base.uvOffset, uvScale: base.uvScale, alpha: overlay.alpha,
            glossiness: overlay.glossiness, specularColor: overlay.specularColor,
            specularStrength: overlay.specularStrength, doubleSided: overlay.doubleSided,
            alphaBlend: false, alphaTestThreshold: nil, shading: shading, drawState: drawState
        )
    }
}
