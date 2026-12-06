#pragma once

#include "ShaderCommon.h"

// How far weather wind bends one grass vertex at `time`: only upper vertices move, and the
// wave period and phase keep neighbouring blades apart. The motion pass also calls it with
// last frame's time and wind.
static inline float2 grassWindBend(
    float3 position,
    const device InstanceTransform &instance,
    constant GrassDrawUniforms &draw,
    float time,
    float2 wind)
{
    float height = saturate((position.z - draw.modelMinimumZ) * draw.inverseModelHeight);
    float wavePeriod = max(instance.grassParameters.x, 0.1);
    float phase = time / wavePeriod + instance.grassParameters.y;
    float oscillation = sin(phase * 6.28318530718);
    float bend = height * height * (72.0 + 24.0 * oscillation);
    return wind * bend;
}

/// How much of a blade shows at `world`: 1 inside the fade start, 0 at the draw distance.
static inline float grassDistanceFade(float3 world, constant FrameUniforms &frame)
{
    float fadeWidth = max(frame.grassFadeDistances.y - frame.grassFadeDistances.x, 1.0);
    return saturate(
        (frame.grassFadeDistances.y - distance(world, frame.cameraPosition)) / fadeWidth);
}
