#include "ShaderCommon.h"

// The game's blurred copy for the depth of field
// (docs/skyrim/rendering/post-effects.md#the-games-blur): the quarter-size copy blurred across,
// then down, with a 5-tap Gaussian. Where the stored depth steps, the result moves back toward the
// unblurred centre by up to a half.

constant float focusWeights[3] = {0.38774, 0.24477, 0.06136};

// The stored depth at the centre of a quarter-size texel.
static inline float focusDepth(uint2 cell, depth2d<float> depth)
{
    uint2 last = uint2(depth.get_width(), depth.get_height()) - 1;
    return depth.read(min(cell * 4 + 2, last));
}

static inline float3 focusBlur(uint2 gid, int2 axis, texture2d<float> source, depth2d<float> depth)
{
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float3 centre = source.read(gid).rgb;
    float centreDepth = focusDepth(gid, depth);
    float3 sum = centre * focusWeights[0];
    float step = 0.0;
    for (int offset = -2; offset <= 2; ++offset) {
        if (offset == 0) {
            continue;
        }
        uint2 tap = uint2(clamp(int2(gid) + axis * offset, int2(0), last));
        sum += source.read(tap).rgb * focusWeights[abs(offset)];
        step += centreDepth - focusDepth(tap, depth);
    }
    float edge = min(abs(step) * 25.0, 1.0);
    return mix(sum, centre, 0.5 * smoothstep(0.0, 1.0, edge));
}

kernel void focusBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    output.write(float4(focusBlur(gid, int2(1, 0), source, depth), 1.0), gid);
}

kernel void focusBlurDown(
    uint2 gid [[thread_position_in_grid]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    output.write(float4(focusBlur(gid, int2(0, 1), source, depth), 1.0), gid);
}
