#ifndef LandSpecular_h
#define LandSpecular_h

#include "ShaderCommon.h"

/// Blinn-Phong point-light specular: each light's own half vector, the diffuse falloff,
/// and its shadow (docs/skyrim/world/terrain.md).
static inline float3 pointSpecular(
    float3 worldPosition,
    float3 normal,
    float3 toEye,
    float power,
    const device PointLightUniform *lights,
    uint count,
    PointShadows shadows = pointShadowsLit)
{
    float3 sum = 0.0;
    for (uint index = 0; index < count; ++index) {
        float3 toLight = lights[index].positionRadius.xyz - worldPosition;
        float distanceToLight = length(toLight);
        if (isPastRadius(lights[index], distanceToLight)) {
            continue;
        }
        float radius = max(lights[index].positionRadius.w, 0.0001);
        float reach = saturate(distanceToLight / radius);
        float3 halfVector = normalize(toLight / max(distanceToLight, 0.0001) + toEye);
        float shine = pow(saturate(dot(normal, halfVector)), power);
        sum += lights[index].colorFalloff.rgb * (1.0 - reach * reach) * shine *
               pointShadowAt(shadows, index);
    }
    return sum;
}

#endif /* LandSpecular_h */
