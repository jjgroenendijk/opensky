#pragma once

#include "ShaderCommon.h"

// The game's grass sway (docs/skyrim/world/grass.md): always along world +Y, by the wind
// strength `wind.x`, the square of the vertex alpha, and a wave that runs over the land.
// The motion pass also calls it with last frame's time and wind.
static inline float2 grassWindBend(
    float3 world, float weight, const device InstanceTransform &instance, float time, float2 wind)
{
    float clock = time * 6.28318530718 * instance.grassParameters.x / 600.0;
    float a = 0.4 * (clock - (world.x + world.y) / 128.0);
    float wave =
        0.3 * (sin(M_PI_F * sin(a)) + sin(2.0 * M_PI_F * sin(a))) + 0.2 * cos(M_PI_F * cos(a));
    return float2(0.0, wind.x * 0.5 * weight * weight * wave);
}

/// How much of a blade shows at `world`: 1 inside the fade start, 0 at the draw distance.
static inline float grassDistanceFade(float3 world, constant FrameUniforms &frame)
{
    float fadeWidth = max(frame.grassFadeDistances.y - frame.grassFadeDistances.x, 1.0);
    return saturate(
        (frame.grassFadeDistances.y - distance(world, frame.cameraPosition)) / fadeWidth);
}
