// The rings in the layout the water shader reads (docs/skyrim/rendering/water.md).

import OpenSkyRenderCore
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
