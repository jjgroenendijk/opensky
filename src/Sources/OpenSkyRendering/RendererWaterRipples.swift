// Rings on the water and the view from under it: splashes and waders start rings,
// rain adds its own, and a camera below a water surface sees the water's under-water
// fog (docs/rendering/water.md).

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
    /// A splash at the surface: a heavy one is strength 1.
    public func addWaterRipple(at position: SIMD3<Float>, strength: Float) {
        waterRipples.add(at: position, strength: strength, time: animationTime)
    }

    /// The actors and bodies standing in water this frame; each starts a ring per step.
    public func updateWaders(_ waders: [(key: ReferenceKey, position: SIMD3<Float>)]) {
        for wader in waders {
            waterRipples.wade(wader.key, at: wader.position, time: animationTime)
        }
        waterRipples.keepWaders(Set(waders.map(\.key)))
    }

    /// Whether the camera is under a water surface, and that water's `INAM` image space.
    public var cameraWater: (underWater: Bool, imageSpace: FormID?) {
        let look = waterAboveCamera
        return (look != nil, look?.underwaterImageSpace)
    }

    /// The look of the water whose surface is over the camera, or nil above water.
    var waterAboveCamera: WaterLook? {
        let camera = frameInput.view.position
        for item in scene.water {
            guard let bounds = item.bounds else { continue }
            let inside = camera.x >= bounds.min.x && camera.x <= bounds.max.x
                && camera.y >= bounds.min.y && camera.y <= bounds.max.y
            if inside, camera.z < bounds.max.z {
                return item.look
            }
        }
        return nil
    }

    /// The `WATR` under-water fog: a straight ramp from the near to the far plane to the
    /// whole shallow colour, which the weather's water multiplier scales. The fog amount is
    /// not used (docs/rendering/water.md#under-the-water).
    func setUnderwaterFog(_ uniforms: inout PostEffectUniforms) {
        guard let look = waterAboveCamera else { return }
        let fog = look.shading.underwaterFog
        let multiplier = frameInput.weather?.waterMultiplier ?? SIMD3(repeating: 1)
        uniforms.underwaterFogColour = SIMD4(
            simd_clamp(look.shallowColor * multiplier, .zero, .one),
            1
        )
        uniforms.underwaterFog = SIMD4(fog.x, max(fog.y, fog.x + 1), 0, 0)
    }
}
