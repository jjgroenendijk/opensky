// A camera below a water surface sees that water's under-water fog and image space
// (docs/skyrim/rendering/water.md#under-the-water).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// Whether the camera is under a water surface, and that water's `INAM` image space.
    public var cameraWater: (underWater: Bool, imageSpace: FormID?) {
        let look = waterAboveCamera
        return (look != nil, look?.underwaterImageSpace)
    }

    /// The look of the water whose surface is over the camera, or nil above water. The distant
    /// water leaves a hole at the camera, which its bounds do not show, so it never counts.
    var waterAboveCamera: WaterLook? {
        let camera = frameInput.view.position
        for item in scene.water where !item.isDistant {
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
    /// not used (docs/skyrim/rendering/water.md#under-the-water).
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
