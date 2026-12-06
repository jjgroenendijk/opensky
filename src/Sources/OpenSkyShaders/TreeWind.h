#pragma once

#include "ShaderCommon.h"

// Tree sway grows with height like a tilt; leaves flutter by their wind weight and fade
// with distance. The scales are OpenSky's (docs/rendering/trees.md).
constant float treeSwayTilt = 0.1;
constant float leafSideShare = 0.5;

/// The offset at `time` under `wind` (xy direction, z speed, w leaf fade distance). The
/// motion pass calls it with last frame's time and wind too.
static inline float3 treeWindOffsetAt(
    float3 world,
    float weight,
    float3 origin,
    float4 motion,
    float4 wind,
    float time,
    float3 camera)
{
    float speed = wind.z;
    if (speed <= 0.0 || (motion.x <= 0.0 && motion.w <= 0.0)) {
        return 0.0;
    }
    float2 direction = wind.xy;
    float phase = dot(origin.xy, float2(0.0013, 0.0021));
    float height = max(world.z - origin.z, 0.0);
    float swing = 0.75 + 0.25 * sin(6.28318530718 * motion.y * time + phase);
    float3 offset = float3(direction * (motion.x * speed * treeSwayTilt * height * swing), 0.0);
    if (motion.w > 0.0) {
        float fade = saturate(1.0 - distance(origin, camera) / max(wind.w, 1.0));
        float wave =
            sin(6.28318530718 * motion.w * time + phase * 7.0 + (world.x + world.y) * 0.05);
        float flutter = motion.z * weight * speed * fade * wave;
        offset += float3(direction * flutter * leafSideShare, flutter);
    }
    return offset;
}

static inline float3 treeWindOffset(
    float3 world,
    float weight,
    float3 origin,
    constant DrawUniforms &draw,
    constant FrameUniforms &frame)
{
    return treeWindOffsetAt(
        world, weight, origin, draw.windMotion, frame.treeWind, frame.animationTime,
        frame.cameraPosition);
}
