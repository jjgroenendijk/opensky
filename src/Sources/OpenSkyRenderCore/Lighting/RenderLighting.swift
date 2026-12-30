// Renderer-facing cell lighting: resolved ambient/directional/fog plus
// placed point lights. No plugin types cross into shader/renderer code.

public import OpenSkyFormatsESM
import simd

nonisolated public struct FogParameters: Equatable, Sendable {
    public let nearColor: SIMD3<Float>
    public let farColor: SIMD3<Float>
    public let nearDistance: Float
    public let farDistance: Float
    public let power: Float
    public let maximum: Float

    public init(
        nearColor: SIMD3<Float>,
        farColor: SIMD3<Float>,
        nearDistance: Float,
        farDistance: Float,
        power: Float,
        maximum: Float
    ) {
        self.nearColor = nearColor
        self.farColor = farColor
        self.nearDistance = nearDistance
        self.farDistance = farDistance
        self.power = power
        self.maximum = maximum
    }
}

nonisolated public struct RenderLighting: Equatable, Sendable {
    public let ambientColor: SIMD3<Float>
    public let directionalAmbient: DirectionalAmbientColors
    /// Unit vector: direction the cell directional light travels.
    public let directionalDirection: SIMD3<Float>
    public let directionalColor: SIMD3<Float>
    public let fog: FogParameters?
    /// The cell's light fade begin and end; nil for the default distances.
    public var lightFade: SIMD2<Float>?

    public init(
        ambientColor: SIMD3<Float>,
        directionalAmbient: DirectionalAmbientColors,
        directionalDirection: SIMD3<Float>,
        directionalColor: SIMD3<Float>,
        fog: FogParameters?
    ) {
        self.ambientColor = ambientColor
        self.directionalAmbient = directionalAmbient
        self.directionalDirection = directionalDirection
        self.directionalColor = directionalColor
        self.fog = fog
    }
}

nonisolated public struct RenderPointLight: Equatable, Sendable {
    public internal(set) var position: SIMD3<Float>
    public let radius: Float
    public let color: SIMD3<Float>
    public let falloffExponent: Float
    /// Flicker or pulse; nil for a steady light.
    public var animation: RenderLightAnimation?
    /// A shadow-casting light lights no effect shape.
    public let castsShadows: Bool
    /// The `XLIG` bias as stored (docs/skyrim/rendering/shadows.md#the-depth-bias).
    public let shadowDepthBias: Float
    /// The kind of shadow view, for a light that casts shadows.
    public var shadowShape = PointShadowShape.omni(.world)
    /// `LIGH` flag `0x2000`: lights only objects in its room and the rooms its portals
    /// join (docs/skyrim/formats/lighting.md).
    public var portalStrict = false
    /// False for a reference with header flag `0x20000`: the land takes no light from it.
    public var lightsLandscape = true
    /// A reference flagged "never fades" skips the distance fade.
    public var neverFades = false
    /// The region an `XEMI` names: its weather's effect lighting tints this light
    /// (docs/skyrim/world/distant-lod.md#window-glow).
    public var emittanceRegion: UInt32?
    /// The placed reference the light belongs to, 0 for any other light.
    public var reference: UInt32 = 0
    /// The fade value of the record, which `color` holds as a factor.
    public var recordBrightness: Float = 1
    /// Set when the light's own model moves the node it hangs on.
    public var mount: LightMount?

    public init(
        position: SIMD3<Float>,
        radius: Float,
        color: SIMD3<Float>,
        falloffExponent: Float,
        animation: RenderLightAnimation? = nil,
        castsShadows: Bool = false,
        shadowDepthBias: Float = 1
    ) {
        self.position = position
        self.radius = radius
        self.color = color
        self.falloffExponent = falloffExponent
        self.animation = animation
        self.castsShadows = castsShadows
        self.shadowDepthBias = shadowDepthBias
    }

    /// The factor on the light colour: the region colour with each channel capped at 1,
    /// times the weather transition fraction. A light without a known region colour keeps
    /// its own colour.
    public func regionTint(_ regions: RegionEmittance) -> SIMD3<Float> {
        guard let region = emittanceRegion, let colour = regions.colours[region] else {
            return SIMD3(repeating: 1)
        }
        return simd_min(colour, SIMD3(repeating: 1)) * regions.transition
    }

    /// Position and colour this frame; a steady light or no `state` gives the base values. A
    /// script's `brightness` takes the place of the record's, and stops flicker and pulse.
    public func animated(
        by state: LightAnimationState?, brightness: Float? = nil
    ) -> (position: SIMD3<Float>, color: SIMD3<Float>) {
        if let brightness {
            return (position, color / recordBrightness * brightness)
        }
        guard let state, let animation else { return (position, color) }
        let sample = animation.sample(state.phases(of: animation, radius: radius))
        return (position + sample.offset, color * sample.intensity)
    }
}

/// Each `XEMI` region's weather `Effect Lighting` colour for one frame.
nonisolated public struct RegionEmittance: Sendable, Equatable {
    /// The key of the sky statics colour (`NAM0` component 13), which lights a weather's
    /// `TNAM` statics. No form ID reaches it.
    public static let skyStaticsKey: UInt32 = 0xFFFF_FF13

    public var colours: [UInt32: SIMD3<Float>]
    /// The weather transition fraction, 1 when no weather fades out; it scales region lights.
    public var transition: Float

    public init(colours: [UInt32: SIMD3<Float>] = [:], transition: Float = 1) {
        self.colours = colours
        self.transition = transition
    }
}

nonisolated extension FogParameters {
    /// The farthest fog a cell or a lighting template gives.
    public static let farthestCellFog: Float = 163_840

    /// The game's two rules for the fog of `XCLL` and a lighting template: a far of 0 or less, or
    /// past the farthest, is the farthest; a near of 0 or less, or past the far, is far × 0.17.
    /// NaN passes through (docs/skyrim/sky/modes.md#fog-distances).
    public static func cellDistances(near: Float, far: Float) -> (near: Float, far: Float) {
        let far = far <= 0 || far > farthestCellFog ? farthestCellFog : far
        let near = near <= 0 || near > far ? far * 0.17 : near
        return (near, far)
    }
}
