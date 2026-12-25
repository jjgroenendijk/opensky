// A head part with the solid tint flag draws its FaceGen shapes as skin.
// See docs/skyrim/formats/head-parts.md#hdpt.

nonisolated extension ModelSurfaceOverride {
    /// `skinned` for a body part or a worn model, whose FaceGen shapes draw as skin too.
    public static func worn(
        _ surface: ModelSurfaceOverride?, skinTone: SIMD3<Float>?
    ) -> ModelSurfaceOverride? {
        var worn = skinned(surface, skinTone: skinTone)
        if skinTone != nil {
            worn?.solidTint = true
        }
        return worn
    }

    /// A FaceGen shape as a skin-tint shape: no face tint, detail map, or hair lighting.
    static func skin(_ material: Material) -> Material {
        var shading = material.shading
        shading.terms.remove([.faceDetail, .hairSoftLighting])
        shading.detailTexture = nil
        return Material(
            diffuseTexture: material.diffuseTexture, normalTexture: material.normalTexture,
            uvOffset: material.uvOffset, uvScale: material.uvScale, alpha: material.alpha,
            glossiness: material.glossiness, specularColor: material.specularColor,
            specularStrength: material.specularStrength, doubleSided: material.doubleSided,
            alphaBlend: material.alphaBlend, alphaTestThreshold: material.alphaTestThreshold,
            additiveBlend: material.additiveBlend, effect: material.effect,
            waterSurface: material.waterSurface, tintTexture: nil, tintsSkin: true,
            tintsHair: false, isFaceGen: false, shading: shading,
            drawState: material.drawState, animation: material.animation
        )
    }
}
