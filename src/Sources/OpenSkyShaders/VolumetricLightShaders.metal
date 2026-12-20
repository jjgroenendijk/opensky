#include "ShaderCommon.h"
#include "PostEffects.h"

// The volumetric light grid (docs/skyrim/rendering/post-effects.md#volumetric-light): one thread
// per screen column walks the view ray through it, slice by slice. Slice s samples the air
// at share (s + j) / slices, which is even in `depth ^ range`, and writes the running sum
// of lit share times density over the slice count. The offset j moves through 8 steps,
// one per frame, as the game's frame counter moves its jitter.
kernel void volumetricLightGrid(
    uint2 gid [[thread_position_in_grid]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d_array<float> shadowMap [[texture(PostComputeTextureIndexShadowMap)]],
    sampler compare [[sampler(SamplerIndexShadowCompare)]],
    texture3d<float, access::write> grid [[texture(PostComputeTextureIndexOutput)]])
{
    uint3 size = uint3(grid.get_width(), grid.get_height(), grid.get_depth());
    if (any(gid >= size.xy)) {
        return;
    }
    float2 uv = (float2(gid) + 0.5) / float2(size.xy);
    float3 direction = normalize(postWorldPosition(uv, 0.5, post) - frame.cameraPosition);
    float near = post.volumetricPhase.y;
    float exponent = max(post.volumetricLight.z, 1.0);
    float slices = float(size.z);
    float jitter = (fmod(post.camera.w, 8.0) + 0.5) / 8.0;
    float sum = 0.0;
    for (uint slice = 0; slice < size.z; ++slice) {
        float share = (float(slice) + jitter) / slices;
        // The distance of a slice; past the sun cascades the air counts as lit.
        float along = near / max(1.0 - pow(share, 1.0 / exponent), 1.0e-5);
        float3 point = frame.cameraPosition + direction * min(along, 60000.0);
        float lit = frame.shadowsEnabled == 0 ? 1.0 : postSunLit(point, frame, shadowMap, compare);
        sum += lit * postAirDensity(point, frame.cameraPosition, frame.animationTime, post);
        grid.write(float4(sum / slices), uint3(gid, slice));
    }
}

// The game's apply step: each pixel reads the grid at its depth, then blends with last
// frame's result at the same world point, with the game's history weight of 0.75. It
// writes the sum and the camera distance, which the depth-aware blur reads.
kernel void volumetricLightApply(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture3d<float> grid [[texture(PostComputeTextureIndexVolumetricGrid)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    uint2 size = uint2(output.get_width(), output.get_height());
    if (any(gid >= size)) {
        return;
    }
    float2 uv = (float2(gid) + 0.5) / float2(size);
    float stored = depth.sample(postNearest, uv);
    bool sky = stored >= 1.0;
    float3 world = postWorldPosition(uv, sky ? 0.5 : stored, post);
    float range = sky ? 1.0e9 : distance(world, post.camera.xyz);
    float sum = postVolumetricSum(uv, range, sky, post, grid);
    if (post.volumetricLight.y > 0.5) {
        // The sky reprojects by its direction: a point far along the view ray.
        float3 point = sky ? post.camera.xyz + normalize(world - post.camera.xyz) * 1.0e6 : world;
        float4 clip = post.previousViewProjection * float4(point, 1.0);
        float2 previous = float2(clip.x, -clip.y) / clip.w * 0.5 + 0.5;
        if (clip.w > 0.0 && all(previous >= 0.0) && all(previous <= 1.0)) {
            sum = mix(sum, history.sample(postLinear, previous).r, 0.75);
        }
    }
    output.write(float4(sum, range, 0.0, 0.0), gid);
}
