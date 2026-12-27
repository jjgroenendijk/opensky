#pragma once

// BSEffectShaderProperty shading: unlit, base color, palette, and falloff, as the game's
// effect shader works (docs/skyrim/rendering/effect-shapes.md).

#include "ShaderCommon.h"

struct EffectTerms
{
    uint flags;
    /// Start and stop angle cosines, then start and stop opacity.
    float4 falloff;
    float4 baseColor;
    float baseColorScale;
};

// The colour is in stored values, which the game multiplies: `effectOutput` ends them.
static inline float4 effectShade(
    float4 base,
    float4 vertexColor,
    float3 normal,
    float3 toEye,
    EffectTerms terms,
    texture2d<float> palette,
    float fade)
{
    constexpr sampler paletteSampler(filter::linear, address::clamp_to_edge);
    uint flags = terms.flags;
    float4 tint = (flags & EffectFlagVertexColors) != 0 ? vertexColor : float4(1.0);
    tint.a = (flags & EffectFlagVertexAlpha) != 0 ? vertexColor.a : 1.0;
    float falloff = 1.0;
    if ((flags & EffectFlagFalloff) != 0) {
        float4 range = terms.falloff;
        float facing = smoothstep(range.y, range.x, abs(dot(normal, toEye)));
        falloff = mix(max(range.w, 0.0), min(range.z, 1.0), facing);
    }
    float4 glow = terms.baseColor;
    float3 stored = storedTexel(base.rgb);
    float3 rgb = stored * tint.rgb * glow.rgb;
    float alpha = base.a * tint.a * falloff * glow.a * fade;
    if ((flags & EffectFlagPaletteColor) != 0) {
        float2 at = saturate(float2(stored.g, tint.r * glow.r));
        rgb = storedTexel(palette.sample(paletteSampler, at).rgb);
    }
    // The fade goes into the lookup, and the palette's alpha is used as it is.
    if ((flags & EffectFlagPaletteAlpha) != 0) {
        float2 at = saturate(float2(base.a, tint.a * glow.a * falloff * fade));
        alpha = palette.sample(paletteSampler, at).a;
    }
    return float4(rgb * terms.baseColorScale, alpha);
}

// Soft effect: the shape fades in over `softDepth` units in front of the scene behind
// it, so smoke and fire cards show no hard line where they cross the ground.
static inline float softEffectFade(
    float2 pixel,
    float3 worldPosition,
    float softDepth,
    constant FrameUniforms &frame,
    depth2d<float> sceneDepth)
{
    bool allowed = (frame.shadingTerms & uint(ShadingTermSoftEffect)) != 0;
    float4 unproject = frame.sceneDepthUnproject;
    if (!allowed || unproject.z < 0.5 || softDepth <= 0.0) {
        return 1.0;
    }
    float stored = sceneDepth.read(uint2(pixel));
    float behind = unproject.y / (stored + unproject.x);
    float own = dot(worldPosition - frame.cameraPosition, frame.cameraForward);
    return saturate((behind - own) / softDepth);
}

// The soft fade of an effect with the soft flag; 1 for any other.
static inline float effectSoftFade(
    uint flags,
    float2 pixel,
    float3 worldPosition,
    float softDepth,
    constant FrameUniforms &frame,
    depth2d<float> sceneDepth)
{
    return (flags & EffectFlagSoft) != 0
               ? softEffectFade(pixel, worldPosition, softDepth, frame, sceneDepth)
               : 1.0;
}

struct EffectLightInput
{
    uint flags;
    /// Share of the scene light, 0 to 1.
    float influence;
    float3 worldPosition;
    float3 normal;
    float3 toEye;
    /// rgb the reference's emittance, a 1 when it has one.
    float4 emittance;
};

// What multiplies an effect's stored colour: the reference's emittance on an
// external-emittance shape, else the scene light on an effect-lit one, by the influence.
static inline float3 effectLight(
    EffectLightInput input,
    constant FrameUniforms &frame,
    const device PointLightUniform *pointLights,
    uint pointLightCount)
{
    uint frameTerms = frame.shadingTerms;
    bool external = (input.flags & EffectFlagExternalEmittance) != 0 &&
                    (frameTerms & uint(ShadingTermExternalEmittance)) != 0 &&
                    input.emittance.a > 0.0;
    if (external) {
        return mix(float3(1.0), input.emittance.rgb, saturate(input.influence));
    }
    bool lit =
        (input.flags & EffectFlagLit) != 0 && (frameTerms & uint(ShadingTermEffectLighting)) != 0;
    if (!lit) {
        return 1.0;
    }
    // The game's effect light: up to 4 point lights by `1 - saturate(d^2 / r^2)`, plus the
    // directional colour, with no facing term (docs/skyrim/rendering/effect-shapes.md).
    float3 light = frame.effectLightColor;
    for (uint index = 0; index < min(pointLightCount, 4u); ++index) {
        float3 toLight = pointLights[index].positionRadius.xyz - input.worldPosition;
        float radius = max(pointLights[index].positionRadius.w, 0.0001);
        light += pointLights[index].colorFalloff.rgb *
                 (1.0 - saturate(dot(toLight, toLight) / (radius * radius)));
    }
    return mix(float3(1.0), light, saturate(input.influence));
}

// Ends an effect's stored colour with the fog and the output scale, as a linear value. An
// additive one only loses light to the fog, which already covers the picture behind it.
static inline float3
effectOutput(float3 stored, float fog, bool fadesToBlack, constant FrameUniforms &frame)
{
    float3 towards = fadesToBlack ? float3(0.0) : mix(frame.fogNearColor, frame.fogFarColor, fog);
    return toLinear(mix(stored, towards, fog) * frame.litOutputScale);
}

// What a multiplying effect multiplies the frame by. The fog goes by the pair of blend modes in
// the file (docs/skyrim/rendering/effect-shapes.md#fog-by-the-blend-pair).
static inline float3 multiplyFactor(
    float3 stored,
    float alpha,
    uint effectFlags,
    float3 worldPosition,
    constant FrameUniforms &frame)
{
    float fog = blendedFogAt(worldPosition, frame).y;
    if ((effectFlags & EffectFlagFogsToWhite) == 0) {
        return effectOutput(stored, fog, false, frame);
    }
    float3 factor = mix(stored, float3(1.0), saturate(1.5 * fog));
    bool keepsFrame = (effectFlags & EffectFlagKeepsFrame) != 0;
    return toLinear(keepsFrame ? factor * alpha + 1.0 - alpha : factor);
}
