#include "ShaderCommon.h"
#include "PostEffects.h"
#include "SnowShading.h"

// The game's snow subsurface (docs/skyrim/world/terrain.md#snow-subsurface): 11 taps on a screen
// diagonal, scaled by the linear depth, blur the snow and darken its mid tones toward a tenth
// of the sunlight colour. It works in the game's stored colour values, before the fog. The pass
// then adds the snow sheen, and leaves the plain mask in the alpha.
constant float snowSubsurfaceOffsets[5] = {0.08, 0.32, 0.72, 1.28, 2.0};
constant float3 snowSubsurfaceWeights[5] = {
    float3(0.0793803, 0.113491, 0.0771802), float3(0.0209261, 0.0358608, 0.0821904),
    float3(0.00643685, 0.0130999, 0.03639), float3(0.00084214, 0.00282018, 0.0192831),
    float3(0.0000507566, 0.000184771, 0.00471691)};

// The linear view depth behind a stored depth, at most 50,000 units.
static inline float snowViewDepth(float stored, constant FrameUniforms &frame)
{
    float2 unproject = frame.sceneDepthUnproject.xy;
    return clamp(unproject.y / (stored + unproject.x), 0.0, 50000.0);
}

kernel void snowSubsurface(
    uint2 gid [[thread_position_in_grid]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> scene [[texture(PostComputeTextureIndexScene)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    uint2 size = uint2(output.get_width(), output.get_height());
    if (any(gid >= size)) {
        return;
    }
    float4 pixel = scene.read(gid);
    float2 snow = unpackSnow(pixel.a);
    float mask = snow.x;
    float stored = depth.read(gid);
    if (mask <= 0.0) {
        output.write(pixel, gid);
        return;
    }
    // OpenSky fogs and scales each surface in its own shader, so both come out first.
    float z = snowViewDepth(stored, frame);
    float2 fog = fogAtDistance(z, frame);
    float3 fogPart = mix(frame.fogNearColor, frame.fogFarColor, fog.y) * fog.y;
    float keep = max(1.0 - fog.y, 0.001);
    float3 c = max(toGamma(pixel.rgb) / litOutputScale - fogPart, 0.0) / keep;
    float2 texel = 1.0 / float2(size);
    float2 uv = (float2(gid) + 0.5) * texel;
    float2 reach = float2(3.906, 6.944) / max(z, 1.0);
    float3 blur = c * float3(0.784728, 0.669086, 0.560479);
    for (int tap = 0; tap < 5; ++tap) {
        for (int side = -1; side <= 1; side += 2) {
            float2 tapUV = clamp(
                uv + float(side) * snowSubsurfaceOffsets[tap] * reach, texel * 0.5,
                1.0 - texel * 0.5);
            float3 tapStored = toGamma(scene.sample(postLinear, tapUV).rgb);
            float3 tapColour = max(tapStored / litOutputScale - fogPart, 0.0) / keep;
            float tapDepth = snowViewDepth(depth.sample(postNearest, tapUV), frame);
            tapColour = mix(tapColour, c, min(abs(z - tapDepth) * 0.05, 1.0));
            blur += tapColour * snowSubsurfaceWeights[tap];
        }
    }
    float luma = dot(blur, float3(0.3, 0.59, 0.11));
    float3 dark = 0.1 * frame.grassLight.rgb;
    float3 soft = mix(max(mix(dark, c, luma), 0.0), blur, luma);
    float3 lit = mix(c, soft, mask) + snow.y * mask;
    float3 shaded = (fogPart + lit * keep) * litOutputScale;
    output.write(float4(min(toLinear(shaded), 1.0), -mask), gid);
}
