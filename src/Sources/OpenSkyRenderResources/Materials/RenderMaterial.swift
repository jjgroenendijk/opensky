// The GPU side of a material: its textures resolved, its scalars ready for the
// draw uniforms, and its draw state.

import Foundation
@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore

/// Resolves a material's texture key to a ready MTLTexture. `key` nil means
/// the material has no texture — implementations return a placeholder.
public typealias TextureProvider = (_ key: String?, _ usage: TextureUsage) -> any MTLTexture

/// GPU-side material: resolved diffuse texture + the scalar parameters the
/// shader consumes. A blended static shape draws in the blended pass after water.
nonisolated public struct RenderMaterial: Sendable {
    public let diffuse: any MTLTexture
    public let uvOffset: SIMD2<Float>
    public let uvScale: SIMD2<Float>
    public let alpha: Float
    /// nil -> opaque pipeline; set -> alpha-test pipeline variant.
    public let alphaTestThreshold: Float?
    /// Render both faces (cull mode none for this draw).
    public let doubleSided: Bool
    public let alphaBlend: Bool
    /// Set for a shape that adds light; it draws with the additive pipelines.
    public let additiveBlend: AdditiveBlend?
    /// Set for an effect shape, which draws unlit.
    public let effect: RenderEffectMaterial?
    /// A water-shader shape: the water pass draws it, not a draw group.
    public let waterSurface: Bool
    public let normal: any MTLTexture?
    /// The face tint of a face, or the neutral grey 128 without one; nil on other shapes.
    public let faceTint: any MTLTexture?
    public let surface: RenderSurfaceMaterial
    public let drawState: MaterialDrawState
    /// The source material, kept only when its shader values can change.
    public let animatedSource: Material?
    /// Replaces the alpha while the mesh plays its autoplay sequences.
    public var autoplayAlpha: AutoplayAlpha?
    /// The values running sequences write, and this material's slot in them.
    private let drive: (values: SequenceMaterialDrive, slot: Int)?

    /// `drive` is for one model copy whose sequences move shader values.
    public init(
        material: Material, drive: (values: SequenceMaterialDrive, slot: Int)? = nil,
        textureProvider: TextureProvider
    ) {
        diffuse = textureProvider(material.diffuseTexture, .color)
        uvOffset = material.uvOffset
        uvScale = material.uvScale
        alpha = material.alpha
        alphaTestThreshold = material.alphaTestThreshold
        doubleSided = material.doubleSided
        alphaBlend = material.alphaBlend
        additiveBlend = material.additiveBlend
        effect = material.effect.map {
            RenderEffectMaterial(
                shading: $0, source: material.diffuseTexture, textureProvider: textureProvider
            )
        }
        waterSurface = material.waterSurface
        normal = material.normalTexture.map { textureProvider($0, .data) }
        faceTint = material.isFaceGen ? textureProvider(material.tintTexture, .color) : nil
        surface = RenderSurfaceMaterial(material: material, textureProvider: textureProvider)
        drawState = material.drawState
        animatedSource = material.animation == nil && drive == nil ? nil : material
        self.drive = drive
    }

    /// Calls `body` with every texture a draw of this material binds, for the
    /// residency set, without building a list.
    public func forEachTexture(_ body: (any MTLTexture) -> Void) {
        body(diffuse)
        for case let texture? in [normal, faceTint, effect?.palette] {
            body(texture)
        }
        surface.forEachTexture(body)
    }
}

/// The draw uniform values a material animation can change.
nonisolated public struct MaterialScalars: Sendable {
    public var uvOffset: SIMD2<Float>
    public var uvScale: SIMD2<Float>
    public var alpha: Float
    public var effectBaseColor: SIMD4<Float>
    public var effectBaseColorScale: Float
    public var effectFalloff: SIMD4<Float>
    public var specular: SIMD4<Float>
    public var emissive: SIMD4<Float>
    /// See `RenderSurfaceMaterial`.
    public var lightingEffects: SIMD4<Float>
    public var multiLayer: SIMD4<Float>
}

nonisolated extension RenderMaterial {
    /// The scalars at `seconds` of animation time; the stored values when nothing animates.
    public func scalars(at seconds: Float) -> MaterialScalars {
        var scalars = keyedScalars(at: seconds)
        guard let value = autoplayAlpha?.value(at: seconds) else { return scalars }
        if effect == nil {
            scalars.alpha = value
        } else {
            scalars.effectBaseColor.w = value
        }
        return scalars
    }

    private func keyedScalars(at seconds: Float) -> MaterialScalars {
        let driven = drive.map { $0.values.values(ofSlot: $0.slot) } ?? [:]
        guard let source = animatedSource, source.animation != nil || !driven.isEmpty else {
            return MaterialScalars(
                uvOffset: uvOffset, uvScale: uvScale, alpha: alpha,
                effectBaseColor: effect?.baseColor ?? .zero,
                effectBaseColorScale: effect?.baseColorScale ?? 1,
                effectFalloff: effect?.falloff ?? .zero,
                specular: surface.specular, emissive: surface.emissive,
                lightingEffects: surface.lightingEffects, multiLayer: surface.multiLayer
            )
        }
        let moved = (source.animation.map { source.animated(by: $0, at: seconds) } ?? source)
            .driven(by: driven)
        return MaterialScalars(
            uvOffset: moved.uvOffset, uvScale: moved.uvScale, alpha: moved.alpha,
            effectBaseColor: moved.effect?.baseColor ?? .zero,
            effectBaseColorScale: moved.effect?.baseColorScale ?? 1,
            effectFalloff: moved.effect?.falloff ?? .zero,
            specular: SIMD4(moved.specularColor * moved.specularStrength, moved.glossiness),
            emissive: SIMD4(moved.shading.emissiveColor, moved.shading.emissiveMultiple),
            lightingEffects: RenderSurfaceMaterial.lightingEffects(moved.shading),
            multiLayer: RenderSurfaceMaterial.multiLayer(moved.shading)
        )
    }
}
