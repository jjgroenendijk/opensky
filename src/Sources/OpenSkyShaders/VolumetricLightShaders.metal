#include "ShaderCommon.h"
#include "PostEffects.h"

// The volumetric light grid (docs/rendering/post-effects.md#volumetric-light): one thread
// per screen column walks the view ray through it, slice by slice. Slice s samples the air
// at its centre share (s + 0.5) / slices, which is even in `depth ^ range`, and writes the
// running sum of lit share times density over the slice count.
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
    float sum = 0.0;
    for (uint slice = 0; slice < size.z; ++slice) {
        float share = (float(slice) + 0.5) / slices;
        // The distance of a slice; past the sun cascades the air counts as lit.
        float along = near / max(1.0 - pow(share, 1.0 / exponent), 1.0e-5);
        float3 point = frame.cameraPosition + direction * min(along, 60000.0);
        float lit = frame.shadowsEnabled == 0 ? 1.0 : postSunLit(point, frame, shadowMap, compare);
        sum += lit * postAirDensity(point, frame.cameraPosition, frame.animationTime, post);
        grid.write(float4(sum / slices), uint3(gid, slice));
    }
}
