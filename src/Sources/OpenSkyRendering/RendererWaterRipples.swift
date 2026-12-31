// Rings on the water: splashes and waders start rings, and rain adds its own
// (docs/skyrim/rendering/water.md).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

nonisolated extension WaterRippleField {
    /// Fills the shader's fixed ring array, which Swift sees as a tuple; unused rings are zero.
    static func write(_ rings: [SIMD4<Float>], into storage: inout some Any) {
        withUnsafeMutableBytes(of: &storage) { raw in
            let slots = unsafe raw.bindMemory(to: SIMD4<Float>.self)
            for index in slots.indices {
                unsafe slots[index] = index < rings.count ? rings[index] : .zero
            }
        }
    }
}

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
