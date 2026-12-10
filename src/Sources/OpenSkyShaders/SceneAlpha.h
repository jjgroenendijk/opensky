#ifndef SceneAlpha_h
#define SceneAlpha_h

#include "ShaderCommon.h"

// What an opaque pixel stores in the scene alpha for the post-effect passes: 0 where snow
// covers it, else 1 plus its screen-space reflection mask.

// The game's mask: a smoothstep of the normal map alpha from 0.1 over a span of 0, times
// the specular strength (docs/rendering/game-screen-effects.md#mask).
static inline float reflectionMask(uint terms, float normalAlpha, float3 specularColour)
{
    if ((terms & uint(ShadingTermSpecular)) == 0) {
        return 0.0;
    }
    float strength = max(specularColour.r, max(specularColour.g, specularColour.b));
    return smoothstep(0.1 - 0.00001, 0.1, normalAlpha) * strength;
}

static inline float sceneAlpha(float snowMask, float reflection)
{
    return snowMask > 0.0 ? 0.0 : 1.0 + reflection;
}

// The reflection mask back from a scene alpha.
static inline float postReflectionMask(float alpha)
{
    return max(alpha - 1.0, 0.0);
}

#endif /* SceneAlpha_h */
