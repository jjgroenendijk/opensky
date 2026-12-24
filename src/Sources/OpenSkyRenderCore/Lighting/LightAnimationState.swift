// The phases of every animated light in the scene (docs/skyrim/formats/light-animation.md).

import OpenSkyFormatsCore
import simd

nonisolated public struct LightAnimationState: Sendable {
    /// A light animates while its reference is nearer to the player than this.
    static let reach: Float = 1024

    private var stored: [UInt32: RenderLightAnimation.Phases] = [:]
    private var random = SplitMix64(seed: SplitMix64.increment)

    public init() {}

    /// One frame of the animated lights. A light past the reach keeps its phases, and a light
    /// that left the scene starts again when it comes back.
    public mutating func advance(
        _ lights: [RenderPointLight], by seconds: Float, player: SIMD3<Float>
    ) {
        var current: [UInt32: RenderLightAnimation.Phases] = [:]
        for light in lights {
            guard let animation = light.animation else { continue }
            let own = phases(of: animation, radius: light.radius)
            guard simd_distance(light.position, player) < Self.reach else {
                current[animation.reference] = own
                continue
            }
            let draws = SIMD3(random.unitFloat(), random.unitFloat(), random.unitFloat())
            current[animation.reference] = animation.advanced(own, by: seconds, draws: draws)
        }
        stored = current
    }

    func phases(
        of animation: RenderLightAnimation, radius: Float
    ) -> RenderLightAnimation.Phases {
        stored[animation.reference] ?? RenderLightAnimation.startPhases(radius: radius)
    }
}
