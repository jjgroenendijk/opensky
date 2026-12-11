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
    public let position: SIMD3<Float>
    public let radius: Float
    public let color: SIMD3<Float>
    public let falloffExponent: Float
    /// Flicker or pulse; nil for a steady light.
    public let animation: RenderLightAnimation?
    /// A shadow-casting light lights no effect shape.
    public let castsShadows: Bool
    /// Scales how far a receiver moves off its surface before the shadow test.
    public let shadowDepthBias: Float
    /// `LIGH` flag `0x2000`: lights only objects in its room and the rooms its portals
    /// join (docs/formats/lighting.md).
    public var portalStrict = false
    /// False for a reference with header flag `0x20000`: the land takes no light from it.
    public var lightsLandscape = true
    /// A reference flagged "never fades" skips the distance fade.
    public var neverFades = false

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

    /// Position and colour at `time` seconds; a steady light or `animated` false
    /// gives the base values.
    public func animated(
        at time: Float,
        enabled: Bool
    ) -> (position: SIMD3<Float>, color: SIMD3<Float>) {
        guard enabled, let animation else { return (position, color) }
        let sample = animation.sample(at: time)
        return (position + sample.offset, color * sample.intensity)
    }
}
