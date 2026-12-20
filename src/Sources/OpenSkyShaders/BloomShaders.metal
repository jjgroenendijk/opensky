#include "ShaderCommon.h"

// The game's bloom (docs/skyrim/rendering/image-space-chain.md#bloom): a quarter-size copy of the
// scene, the part above the threshold blurred across, then down, with 2n + 1 taps one
// quarter-size texel apart, in the game's stored colour values (gamma values here) and times
// the bloom scale. The tone map pass adds the result after its curve.

constexpr sampler bloomLinear(filter::linear, address::clamp_to_edge);

// The game's normalised Gaussian weights for radius n = 1 to 7, the centre first.
constant float bloomWeights[7][8] = {
    {0.787, 0.1065, 0, 0, 0, 0, 0, 0},
    {0.4026, 0.2442, 0.05449, 0, 0, 0, 0, 0},
    {0.2707, 0.2167, 0.1113, 0.03663, 0, 0, 0, 0},
    {0.2042, 0.1802, 0.1238, 0.06628, 0.02763, 0, 0, 0},
    {0.164, 0.1514, 0.1191, 0.07981, 0.04559, 0.02219, 0, 0},
    {0.137, 0.1297, 0.1097, 0.08311, 0.05633, 0.03417, 0.01854, 0},
    {0.1177, 0.113, 0.09997, 0.08151, 0.06125, 0.04242, 0.02708, 0.01593}};

// Each quarter-size texel is the mean of its 4 x 4 block: 4 linear taps, each the mean of a
// 2 x 2 square. The bloom and the depth of field start from it.
kernel void quarterDownsample(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> scene [[texture(PostComputeTextureIndexScene)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    float2 texel = 1.0 / float2(scene.get_width(), scene.get_height());
    float2 centre = (float2(gid) * 4.0 + 2.0) * texel;
    float3 sum = scene.sample(bloomLinear, centre + float2(-1, -1) * texel).rgb +
                 scene.sample(bloomLinear, centre + float2(1, -1) * texel).rgb +
                 scene.sample(bloomLinear, centre + float2(-1, 1) * texel).rgb +
                 scene.sample(bloomLinear, centre + float2(1, 1) * texel).rgb;
    output.write(float4(sum * 0.25, 1.0), gid);
}

static inline float3 bloomBlur(
    uint2 gid,
    int2 axis,
    texture2d<float> source,
    int radius,
    float threshold,
    float scale,
    bool brightPass)
{
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    int row = clamp(radius, 1, 7) - 1;
    float3 sum = 0.0;
    for (int step = -radius; step <= radius; ++step) {
        uint2 tap = uint2(clamp(int2(gid) + axis * step, int2(0), last));
        float3 colour = source.read(tap).rgb;
        if (brightPass) {
            colour = max(toGamma(max(colour, 0.0)) - threshold, 0.0) * scale;
        }
        sum += colour * bloomWeights[row][abs(step)];
    }
    return sum;
}

// The bright pass and the blur across.
kernel void bloomBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    constant ImageSpaceUniforms &uniforms [[buffer(BufferIndexImageSpaceUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    float3 sum = bloomBlur(
        gid, int2(1, 0), source, int(uniforms.bloom.x), uniforms.bloom.y, uniforms.bloom.z, true);
    output.write(float4(sum, 1.0), gid);
}

kernel void bloomBlurDown(
    uint2 gid [[thread_position_in_grid]],
    constant ImageSpaceUniforms &uniforms [[buffer(BufferIndexImageSpaceUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    float3 sum = bloomBlur(gid, int2(0, 1), source, int(uniforms.bloom.x), 0.0, 1.0, false);
    output.write(float4(sum, 1.0), gid);
}

// The full-screen blur (docs/skyrim/rendering/image-space.md#blur-effects): the same Gaussian rows
// with no threshold. n is the radius rounded up to 1 to 7; between whole radii each tap blends
// the rows for n - 1 and n by the radius's fraction above n - 1.
static inline float3
screenBlur(uint2 gid, int2 axis, texture2d<float> source, constant ImageSpaceUniforms &uniforms)
{
    float radius = clamp(uniforms.grading.w, 0.0, 7.0);
    int n = clamp(int(ceil(radius)), 1, 7);
    float share = n > 1 ? radius - float(n - 1) : 1.0;
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float3 sum = 0.0;
    for (int step = -n; step <= n; ++step) {
        uint2 tap = uint2(clamp(int2(gid) + axis * step, int2(0), last));
        float upper = bloomWeights[n - 1][abs(step)];
        float lower = n > 1 && abs(step) < n ? bloomWeights[n - 2][abs(step)] : 0.0;
        sum += source.read(tap).rgb * mix(lower, upper, share);
    }
    return sum;
}

kernel void screenBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    constant ImageSpaceUniforms &uniforms [[buffer(BufferIndexImageSpaceUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    float3 sum = screenBlur(gid, int2(1, 0), source, uniforms);
    output.write(float4(sum, 1.0), gid);
}

kernel void screenBlurDown(
    uint2 gid [[thread_position_in_grid]],
    constant ImageSpaceUniforms &uniforms [[buffer(BufferIndexImageSpaceUniforms)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    float3 sum = screenBlur(gid, int2(0, 1), source, uniforms);
    output.write(float4(sum, 1.0), gid);
}
