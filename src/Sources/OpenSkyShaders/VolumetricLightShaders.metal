// The volumetric light: the sum along each view ray in a grid, read per pixel, blended with
// last frame, and blurred (docs/skyrim/rendering/image-space-chain.md#volumetric-light).

#include "ShaderCommon.h"
#include "PostEffects.h"

// One thread per screen column walks its view ray front to back. The 8 shifts of 0.001 move
// the place across, the place down, and the slice, one step of the counter per frame.
kernel void volumetricLightGrid(
    uint2 gid [[thread_position_in_grid]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d_array<float> shadowMap [[texture(PostComputeTextureIndexShadowMap)]],
    sampler compare [[sampler(SamplerIndexShadowCompare)]],
    texture3d<float, access::write> grid [[texture(PostComputeTextureIndexOutput)]])
{
    uint3 size = uint3(grid.get_width(), grid.get_height(), grid.get_depth());
    uint step = uint(post.camera.w) & 7u;
    float3 shift = 0.001 * float3((step >> 2u) & 1u, (step >> 1u) & 1u, step & 1u);
    float2 uv = float2(gid) / float2(size.xy) + shift.xy;
    float3 direction = normalize(postWorldPosition(uv, 0.5, post) - frame.cameraPosition);
    float ahead = max(dot(direction, postViewForward(post)), 1.0e-3);
    float phase = postLightPhase(dot(direction, -frame.sunDirection), post);
    float near = post.volumetricPhase.y;
    float exponent = max(post.volumetricLight.z, 1.0);
    float sum = 0.0;
    for (uint slice = 0; slice < size.z; ++slice) {
        float share = float(slice) / float(size.z) + shift.z;
        float viewDepth = near / max(1.0 - pow(share, 1.0 / exponent), 1.0e-5);
        float3 point = frame.cameraPosition + direction * (viewDepth / ahead);
        float lit = frame.shadowsEnabled == 0 ? 1.0 : postSunLit(point, frame, shadowMap, compare);
        sum += lit * postAirDensity(point, frame.cameraPosition, post) * phase;
        grid.write(float4(sum), uint3(gid, slice));
    }
}

// The game's 8 x 8 ordered dither, 0 to 63 over 255.
static inline float volumetricDither(uint2 gid)
{
    uint value = 0u;
    for (uint bit = 0u; bit < 3u; ++bit) {
        uint x = (gid.x >> bit) & 1u;
        uint y = (gid.y >> bit) & 1u;
        value += (2u * (x ^ y) + y) << (2u * (2u - bit));
    }
    return float(value) / 255.0;
}

// Reads the grid at the pixel's depth, adds the dither, and blends with last frame's result.
// Beside the light it keeps 1 minus the raw depth, which stays precise far away in 16 bits.
kernel void volumetricLightApply(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture3d<float> grid [[texture(PostComputeTextureIndexVolumetricGrid)]],
    texture2d<float> motions [[texture(PostComputeTextureIndexMotion)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float2 uv = (float2(gid) + 0.5) / float2(output.get_width(), output.get_height());
    float stored = depth.read(gid);
    float nearShare = 0.0;
    if (stored < 1.0) {
        float3 toPixel = postWorldPosition(uv, stored, post) - post.camera.xyz;
        nearShare =
            min(post.volumetricPhase.y / max(dot(toPixel, postViewForward(post)), 1.0), 1.0);
    }
    // The game's power comes from a table of 4096 entries.
    float place = clamp(min(1.0 - nearShare, 0.9999) - 1.0 / 8192.0, 0.0, 4095.0 / 4096.0);
    float slice = pow(place, max(post.volumetricLight.z, 1.0));
    float light = grid.sample(postLinear, float3(uv, slice)).r * post.volumetricLight.x /
                  float(grid.get_depth());
    light += volumetricDither(gid) / 32.0 - 1.0 / 128.0;
    if (post.volumetricLight.y > 0.5) {
        float2 before = uv + motions.read(gid).xy;
        if (all(before >= 0.0) && all(before < 1.0)) {
            float2 previous = history.sample(postLinear, before).rg;
            float change = min(100.0 * abs(nearShare - previous.g), 1.0);
            light = mix(light, previous.r, 0.75 * (1.0 - smoothstep(0.0, 1.0, change)));
        }
    }
    output.write(float4(light, nearShare, 0.0, 0.0), gid);
}

// 5 taps at 0, +-6, and +-12 pixels. A bend or an edge in the depth keeps the pixel as it is.
static inline float
volumetricBlur(uint2 gid, int2 axis, texture2d<float> source, texture2d<float> applied)
{
    constexpr float weights[3] = {0.222338, 0.210431, 0.1784};
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float centre = source.read(gid).r;
    float sum = centre * weights[0];
    float bend = 4.0 * applied.read(gid).g;
    for (int step = 1; step < 3; ++step) {
        for (int side = -1; side <= 1; side += 2) {
            uint2 tap = uint2(clamp(int2(gid) + axis * (6 * step * side), int2(0), last));
            sum += source.read(tap).r * weights[step];
            bend -= applied.read(tap).g;
        }
    }
    return abs(bend) > 0.002 ? centre : sum;
}

kernel void volumetricBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> applied [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(volumetricBlur(gid, int2(1, 0), source, applied)), gid);
}

kernel void volumetricBlurDown(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> applied [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(volumetricBlur(gid, int2(0, 1), source, applied)), gid);
}
