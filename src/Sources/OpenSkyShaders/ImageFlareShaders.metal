// The image-based lens flare: bright parts of the frame bleed into soft streaks along
// the screen axes. Compute passes between the scene copy and the image-space composite
// (docs/skyrim/rendering/game-screen-effects.md#image-based-lens-flare).

#include "ShaderCommon.h"
#include "PostEffects.h"

static inline float flareLuma(float3 colour)
{
    return dot(colour, float3(0.3, 0.59, 0.11));
}

static inline float3 flareBrighter(float3 first, float3 second)
{
    return flareLuma(second) > flareLuma(first) ? second : first;
}

static inline float3 flareTap(texture2d<float> source, float2 uv)
{
    return max(source.sample(postLinear, uv).rgb, 0.0);
}

// Half this frame and half the last one, once the history holds a frame.
static inline float3 flareWithHistory(
    float3 colour, texture2d<float> history, uint2 gid, constant PostEffectUniforms &post)
{
    return post.imageFlare.x > 0.5 ? 0.5 * (colour + history.read(gid).rgb) : colour;
}

// A texel passes when one channel is above the threshold. It then gives its whole
// colour, clamped to 0 to 1, times the effect's strength.
static inline float3 flareKeep(float3 colour, float threshold)
{
    return any(colour > threshold) ? saturate(colour) * 0.7 : float3(0.0);
}

static inline float2 flareUV(uint2 gid, texture2d<float, access::write> output)
{
    return (float2(gid) + 0.5) / float2(output.get_width(), output.get_height());
}

// The game works on its stored colour values, which are gamma values here.
static inline float3 flareSceneTap(texture2d<float> scene, float2 uv)
{
    return toGamma(max(scene.sample(postLinear, uv).rgb, 0.0));
}

// The frame down to a quarter: the brightest of 4 taps, one source texel off the middle.
kernel void imageFlareQuarter(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float2 uv = flareUV(gid, output);
    float2 texel = 1.0 / float2(source.get_width(), source.get_height());
    float3 best = flareSceneTap(source, uv + texel * float2(-1.0, -1.0));
    best = flareBrighter(best, flareSceneTap(source, uv + texel * float2(1.0, -1.0)));
    best = flareBrighter(best, flareSceneTap(source, uv + texel * float2(-1.0, 1.0)));
    best = flareBrighter(best, flareSceneTap(source, uv + texel * float2(1.0, 1.0)));
    output.write(float4(flareWithHistory(best, history, gid, post), 1.0), gid);
}

kernel void imageFlareThreshold(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareKeep(source.read(gid).rgb, 1.0), 1.0), gid);
}

// A quarter of the width: the brightest of 4 taps side by side.
kernel void imageFlareNearWidth(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float2 uv = flareUV(gid, output);
    float step = 1.0 / float(source.get_width());
    float3 best = flareTap(source, uv + float2(-1.5 * step, 0.0));
    best = flareBrighter(best, flareTap(source, uv + float2(-0.5 * step, 0.0)));
    best = flareBrighter(best, flareTap(source, uv + float2(0.5 * step, 0.0)));
    best = flareBrighter(best, flareTap(source, uv + float2(1.5 * step, 0.0)));
    output.write(float4(flareWithHistory(best, history, gid, post), 1.0), gid);
}

// The threshold step again with a threshold of 0, so the strength applies twice. The
// game's lateral repeat is 0 by default: one tap.
kernel void imageFlareLateral(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareKeep(source.read(gid).rgb, 0.0), 1.0), gid);
}

// Half the width again: the brighter of 2 taps.
kernel void imageFlareFarWidth(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float2 uv = flareUV(gid, output);
    float step = 1.0 / float(source.get_width());
    float3 best = flareBrighter(
        flareTap(source, uv + float2(-0.5 * step, 0.0)),
        flareTap(source, uv + float2(0.5 * step, 0.0)));
    output.write(float4(flareWithHistory(best, history, gid, post), 1.0), gid);
}

// A Gaussian of `radius` whole texels with sigma = radius / 2, weights summing to 1,
// times `scale`: the square root of the chain's intensity.
static inline float3
flareBlur(texture2d<float> source, uint2 gid, int2 axis, int radius, float scale)
{
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float sigma = float(radius) * 0.5;
    float3 sum = 0.0;
    float total = 0.0;
    for (int tap = -radius; tap <= radius; ++tap) {
        float weight = exp(-float(tap * tap) / (2.0 * sigma * sigma));
        int2 at = clamp(int2(gid) + axis * tap, int2(0), last);
        sum += source.read(uint2(at)).rgb * weight;
        total += weight;
    }
    return sum / total * scale;
}

// The near chain's intensity is 0.1, the far chain's is 1.
constant float flareNearScale = 0.31622777;

kernel void imageFlareNearBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareBlur(source, gid, int2(1, 0), 7, flareNearScale), 1.0), gid);
}

kernel void imageFlareNearBlurDown(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareBlur(source, gid, int2(0, 1), 2, flareNearScale), 1.0), gid);
}

kernel void imageFlareFarBlurDown(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareBlur(source, gid, int2(0, 1), 2, 1.0), 1.0), gid);
}

kernel void imageFlareFarBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(flareBlur(source, gid, int2(1, 0), 7, 1.0), 1.0), gid);
}

// The far chain added into the near chain: what the composite adds to the frame.
kernel void imageFlareCombine(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> near [[texture(PostComputeTextureIndexSource)]],
    texture2d<float> far [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float3 sum = near.read(gid).rgb + far.sample(postLinear, flareUV(gid, output)).rgb;
    output.write(float4(sum, 1.0), gid);
}
