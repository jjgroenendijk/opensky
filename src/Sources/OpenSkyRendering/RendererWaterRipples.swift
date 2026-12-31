// Rings on the water: splashes and waders start rings, and rain adds its own
// (docs/skyrim/rendering/water.md).

public import OpenSkyFormatsESM
import OpenSkyRenderCore
import simd

extension Renderer {
    /// A splash marks the water as one step of a wader does, whatever its size.
    public func addWaterRipple(at position: SIMD3<Float>) {
        waterRipples.add(
            at: position, strength: WaterRippleField.wakeStrength, time: animationTime
        )
    }

    /// The actors and bodies standing in water this frame; each starts a ring per step.
    public func updateWaders(_ waders: [(key: ReferenceKey, position: SIMD3<Float>)]) {
        for wader in waders {
            waterRipples.wade(wader.key, at: wader.position, time: animationTime)
        }
        waterRipples.keepWaders(Set(waders.map(\.key)))
    }
}
