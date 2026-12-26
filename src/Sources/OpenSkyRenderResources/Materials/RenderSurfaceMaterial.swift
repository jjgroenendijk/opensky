// The lit-surface textures and constants of one material, ready to bind. An
// absent texture stays nil and its term stays off.

@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
import OpenSkyShaderTypes
import simd

nonisolated public struct RenderSurfaceMaterial: Sendable {
    /// ShadingTerm bits.
    public let flags: UInt32
    public let glow: any MTLTexture?
    public let detail: any MTLTexture?
    public let environment: any MTLTexture?
    public let environmentMask: any MTLTexture?
    public let innerLayer: any MTLTexture?
    public let backLight: any MTLTexture?
    public let specular: SIMD4<Float>
    public let emissive: SIMD4<Float>
    public let lightingEffects: SIMD4<Float>
    public let tintColor: SIMD4<Float>
    public let multiLayer: SIMD4<Float>
    /// A static's directional material; nil textures draw its single-pass colour.
    public let projected: RenderProjectedMaterial?
    /// The NIF marks the shape as snow, and as snow under a directional material too.
    public let isSnow: Bool
    public let isSnowBase: Bool

    static func lightingEffects(_ shading: SurfaceShading) -> SIMD4<Float> {
        SIMD4(
            shading.lightingEffect1, shading.lightingEffect2, shading.environmentScale,
            shading.refractionStrength
        )
    }

    /// The sparkle values of a sparkle shape, else the inner layer's.
    static func multiLayer(_ shading: SurfaceShading) -> SIMD4<Float> {
        let layer = shading.multiLayer
        return shading.terms.contains(.sparkle) ? shading.sparkle : SIMD4(
            layer.thickness, layer.refractionScale, layer.innerScale.x, layer.innerScale.y
        )
    }

    public init(material: Material, textureProvider: TextureProvider) {
        let shading = material.shading
        let terms = shading.terms
        func load(_ key: String?, _ usage: TextureUsage) -> any MTLTexture? {
            key.map { textureProvider($0, usage) }
        }
        // The light sum is in gamma space, so its maps keep their stored values.
        glow = load(shading.glowTexture, .data)
        let height = !terms.isDisjoint(with: [.parallax, .landscapeNoise, .sparkle])
        detail = load(shading.detailTexture, height ? .data : .color)
        environment = load(shading.environmentTexture, .cube)
        environmentMask = load(shading.environmentMaskTexture, .data)
        innerLayer = load(shading.innerLayerTexture, .color)
        backLight = load(shading.backLightTexture, .data)
        flags = Self.flags(material: material)
        specular = SIMD4(material.specularColor * material.specularStrength, material.glossiness)
        emissive = SIMD4(shading.emissiveColor, shading.emissiveMultiple)
        lightingEffects = Self.lightingEffects(shading)
        tintColor = SIMD4(shading.tintColor ?? SIMD3(1, 1, 1), 1)
        multiLayer = Self.multiLayer(shading)
        projected = shading.projected.map {
            RenderProjectedMaterial(
                $0,
                diffuse: load($0.diffuseTexture, .color),
                noise: load($0.noiseTexture, .data)
            )
        }
        isSnow = terms.contains(.snow)
        isSnowBase = terms.contains(.snowBase)
    }

    func forEachTexture(_ body: (any MTLTexture) -> Void) {
        let all = [
            glow, detail, environment, environmentMask, innerLayer, backLight,
            projected?.diffuse, projected?.noise
        ]
        for case let texture? in all {
            body(texture)
        }
    }

    private static let termBits: [(SurfaceShading.Terms, ShadingTerm)] = [
        (.modelSpaceNormals, .modelSpaceNormals),
        (.specular, .specular),
        (.specularMap, .specularMap),
        (.emissive, .emissive),
        (.glowMap, .glowMap),
        (.softLighting, .softLighting),
        (.rimLighting, .rimLighting),
        (.backLighting, .backLighting),
        (.faceDetail, .faceDetail),
        (.environment, .environment),
        (.environmentMask, .environmentMask),
        (.parallax, .parallax),
        (.multiLayer, .multiLayer),
        (.anisotropicLighting, .anisotropicLighting),
        (.environmentLightFade, .environmentLightFade),
        (.environmentDistanceFade, .environmentDistanceFade),
        (.externalEmittance, .externalEmittance),
        (.sparkle, .sparkle),
        (.landscapeNoise, .landscapeNoise),
        (.refraction, .refraction),
        (.fireRefraction, .fireRefraction)
    ]

    private static func flags(material: Material) -> UInt32 {
        let terms = material.shading.terms
        var bits = termBits.reduce(UInt32(0)) { bits, pair in
            terms.contains(pair.0) ? bits | UInt32(pair.1.rawValue) : bits
        }
        if material.drawState.screenDoor {
            bits |= UInt32(ShadingTerm.screenDoor.rawValue)
        }
        if material.isFaceGen {
            bits |= UInt32(ShadingTerm.faceTint.rawValue)
        }
        if material.normalTexture != nil {
            bits |= UInt32(ShadingTerm.normalMap.rawValue)
        }
        if material.shading.tintColor != nil {
            bits |= UInt32(ShadingTerm.tintColor.rawValue)
            if material.tintsSkin {
                bits |= UInt32(ShadingTerm.skinTint.rawValue)
            }
        }
        return bits
    }
}
