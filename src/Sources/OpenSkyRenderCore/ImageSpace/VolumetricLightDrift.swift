// How the density noise of the volumetric light moves: along the wind and down, by a new
// random share each frame (docs/skyrim/rendering/post-effects.md#volumetric-light).

public import OpenSkyFormatsCore
import simd

nonisolated public struct VolumetricLightDrift: Equatable, Sendable {
    /// The noise moved by this much, in world units.
    public private(set) var offset = SIMD3<Float>.zero
    private var random: SplitMix64

    public init(seed: UInt64) {
        random = SplitMix64(seed: seed)
    }

    public mutating func advance(
        _ look: VolumetricLightValues, wind: WindState, deltaTime: Float
    ) {
        guard deltaTime > 0 else { return }
        let reach = look.densitySize * deltaTime
        let along = look.densityWindSpeed * wind.speed * reach * share()
        let down = look.densityFallingSpeed * reach * share()
        offset += SIMD3(wind.direction * along, -down)
    }

    private mutating func share() -> Float {
        Float.random(in: 0 ..< 1, using: &random)
    }
}
