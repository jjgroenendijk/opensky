// The GPU half of `EffectShading`: the resolved palette texture and the values
// the static-mesh fragment reads from `DrawUniforms`.

@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
import OpenSkyShaderTypes
import simd

nonisolated public struct RenderEffectMaterial: Sendable {
    /// Nil when the shape names no palette; the diffuse is bound in its place.
    public let palette: any MTLTexture?
    /// The source file is a volume, which the game samples as transparent black.
    public let sourceIsVolume: Bool
    /// `EffectFlag` bits.
    public private(set) var flags: UInt32
    public let baseColor: SIMD4<Float>
    public let baseColorScale: Float
    public let falloff: SIMD4<Float>
    public let softDepth: Float
    public let lightingInfluence: Float
    /// Drawn only on a bloody weapon (`Renderer.encodeWeaponBlood`).
    public let weaponBlood: Bool

    /// `source` is the shape's source texture key, which may name a volume.
    public init(shading: EffectShading, source: String?, textureProvider: TextureProvider) {
        // A palette flag with no palette path would sample the placeholder, so
        // such a shape keeps its texture colors instead.
        let hasPalette = shading.paletteTexture != nil
        let resolved = source.map { textureProvider($0, .effectSource) }
        self.init(
            shading: shading,
            palette: hasPalette && (shading.paletteColor || shading.paletteAlpha)
                ? textureProvider(shading.paletteTexture, .color) : nil,
            sourceIsVolume: resolved?.textureType == .type3D
        )
        if source == nil {
            flags |= UInt32(EffectFlag.noSource.rawValue)
        }
    }

    /// `palette` is the resolved palette texture, nil when the shading uses none.
    public init(
        shading: EffectShading,
        palette: any MTLTexture?,
        sourceIsVolume: Bool = false
    ) {
        self.palette = palette
        self.sourceIsVolume = sourceIsVolume
        flags = Self.flags(shading, hasPalette: palette != nil)
        if sourceIsVolume {
            flags |= UInt32(EffectFlag.sourceVolume.rawValue)
        }
        baseColor = shading.baseColor
        baseColorScale = shading.baseColorScale
        falloff = shading.falloff ?? .zero
        softDepth = shading.softFalloffDepth ?? 0
        lightingInfluence = shading.lightingInfluence ?? 0
        weaponBlood = shading.weaponBlood
    }

    /// The colour multiplies the frame behind it.
    public var multipliesFrame: Bool {
        flags & UInt32(EffectFlag.multiply.rawValue) != 0
    }

    /// Particles with no effect shader, such as generated rain: the particle colour only.
    public static let plainParticles = RenderEffectMaterial(
        shading: EffectShading(
            baseColor: SIMD4(repeating: 1), baseColorScale: 1, paletteTexture: nil,
            paletteColor: false, paletteAlpha: false, falloff: nil, vertexColors: true,
            vertexAlpha: true
        ),
        palette: nil
    )

    /// Plain particles that the precipitation occlusion map can hide.
    public static let precipitation: RenderEffectMaterial = {
        var copy = plainParticles
        copy.flags |= UInt32(EffectFlag.precipitation.rawValue)
        return copy
    }()

    /// `material` as a particle system draws it: a strip system always takes its particle
    /// colour and alpha, any other system only when the shader asks for vertex colours.
    public static func forParticles(
        _ material: RenderEffectMaterial,
        isStrip: Bool
    ) -> RenderEffectMaterial {
        guard isStrip else { return material }
        var copy = material
        copy.flags |= UInt32(EffectFlag.vertexColors.rawValue | EffectFlag.vertexAlpha.rawValue)
        return copy
    }

    /// `EffectFlag` bits; a palette flag needs a palette to sample.
    public static func flags(_ shading: EffectShading, hasPalette: Bool) -> UInt32 {
        let bits: [(Bool, EffectFlag)] = [
            (true, .enabled),
            (hasPalette && shading.paletteColor, .paletteColor),
            (hasPalette && shading.paletteAlpha, .paletteAlpha),
            (shading.falloff != nil, .falloff),
            (shading.vertexColors, .vertexColors),
            (shading.vertexAlpha, .vertexAlpha),
            ((shading.softFalloffDepth ?? 0) > 0, .soft),
            (shading.lightingInfluence != nil, .lit),
            (shading.externalEmittance, .externalEmittance),
            (shading.multiplyBlend != nil, .multiply),
            (shading.multiplyBlend == .keepingFrame, .keepsFrame),
            ([.sourceColour, .keepingFrame].contains(shading.multiplyBlend), .fogsToWhite),
            (shading.addsWithPlainFog, .plainFog)
        ]
        return bits.reduce(0) { $0 | ($1.0 ? UInt32($1.1.rawValue) : 0) }
    }
}

nonisolated extension RenderEffectMaterial {
    /// The numbers a sequence can move on a particle system's shader.
    public struct Look: Equatable, Sendable {
        public var baseColor: SIMD4<Float>
        public var baseColorScale: Float
        public var falloff: SIMD4<Float>
    }

    public func driven(by values: SequenceMaterialValues.Values) -> Look {
        var look = Look(baseColor: baseColor, baseColorScale: baseColorScale, falloff: falloff)
        for (target, value) in values {
            switch target {
            case .emissiveColor: look.baseColor = SIMD4(value, look.baseColor.w)
            case .alpha: look.baseColor.w = value.x
            case .emissiveMultiple: look.baseColorScale = value.x
            case .falloffStartAngle: look.falloff.x = value.x
            case .falloffStopAngle: look.falloff.y = value.x
            case .falloffStartOpacity: look.falloff.z = value.x
            case .falloffStopOpacity: look.falloff.w = value.x
            default: continue
            }
        }
        return look
    }
}
