#pragma once

#include "ShaderCommon.h"

// The game's leaf motion (docs/rendering/trees.md#leaves): a leaf vertex moves out along
// its own normal, by its vertex alpha, with a slow swell of the tree's amplitude and two
// fast waves of the leaf frequency. The weather's wind plays no part.

static inline float treeLeafWave(float u)
{
    float w = abs(2.0 * fract(u + 0.5) - 1.0);
    return w * w * (3.0 - 2.0 * w);
}

/// The model-space offset of one vertex at `time`. `motion` is DrawUniforms.windMotion,
/// `dampen` the start and end distance of FrameUniforms.treeWind. The motion pass calls
/// it with last frame's time too.
static inline float3 treeWindOffsetAt(
    float3 position,
    float3 normal,
    float weight,
    float3 origin,
    float4 motion,
    float2 dampen,
    float time,
    float3 camera)
{
    if (motion.w <= 0.0) {
        return 0.0;
    }
    float amplitude = 1.0;
    float frequency = 1.0;
    float clock = 0.0;
    if (motion.x > 0.5) {
        // Each tree's clock starts at its own point in the 66.7 s swell.
        float start = fract(sin(dot(origin.xy, float2(12.9898, 78.233))) * 43758.5453) * 66.7;
        clock = time + start;
        frequency = motion.w;
        float x = 0.03 * clock * M_PI_F;
        float swell = motion.z * 0.25 * (sin(x) + sin(3.0 * x) + sin(5.0 * x) + sin(7.0 * x));
        float span = max(dampen.y - dampen.x, 1.0);
        float near = 1.0 - (distance(origin, camera) - dampen.x) / span;
        amplitude = swell < 0.0 ? swell : clamp(near * swell, 0.0, swell);
    }
    float phase = position.x + position.y + position.z;
    float wave = treeLeafWave(1.8 * frequency * clock + phase) +
                 0.1 * treeLeafWave(4.5 * frequency * clock + phase);
    return normal * (weight * amplitude * wave);
}

static inline float3 treeWindOffset(
    float3 position,
    float3 normal,
    float weight,
    float3 origin,
    constant DrawUniforms &draw,
    constant FrameUniforms &frame)
{
    return treeWindOffsetAt(
        position, normal, weight, origin, draw.windMotion, frame.treeWind.xy, frame.animationTime,
        frame.cameraPosition);
}

