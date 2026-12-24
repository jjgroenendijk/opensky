#include "ShaderCommon.h"
#include "TreeWind.h"

// Sun-shadow depth pre-pass: each caster renders into one cascade slice,
// depth only. Static and skinned casters take their model matrix from the
// instance/bone path, terrain from ShadowDrawUniforms.modelMatrix. Only the
// alpha-test variant has a fragment, for the diffuse alpha discard.

typedef struct
{
    float4 position [[position]];
    float2 texcoord [[user(texcoord)]];
} ShadowVertexOut;

vertex ShadowVertexOut shadowStaticVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]])
{
    ShadowVertexOut out;
    float4 world = instances[instanceID].modelMatrix * float4(in.position, 1.0);
    out.position = draw.lightViewProjection * world;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    return out;
}

static inline float4 skinnedCasterWorld(
    SkinnedVertexIn in,
    matrix_float4x4 model,
    constant ShadowDrawUniforms &draw,
    const device matrix_float4x4 *bones,
    const device float4 *bonePivots)
{
    uint moving =
        treeMovingBones(draw.treeBoneAmplitude, draw.treeBoneShare, model, draw.cameraPosition.xyz);
    float4 skinPosition = 0.0;
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        uint index = in.boneIndices[influence];
        float4 bonePosition = bones[index] * float4(in.position, 1.0);
        if (moving > 0 && weight > 0.0) {
            float3 moved = bonePosition.xyz;
            treeBoneChain(
                index, moved, bonePivots, moving, model, draw.treeBoneAmplitude,
                draw.treeBoneFrequency, draw.treeBoneFrequency.w);
            bonePosition.xyz = moved;
        }
        skinPosition += weight * bonePosition;
    }
    return model * skinPosition;
}

static inline float4 morphedCasterWorld(
    MorphedSkinnedVertexIn in, matrix_float4x4 model, const device matrix_float4x4 *bones)
{
    float4 skinPosition = 0.0;
    float3 position = in.position + in.morphPositionDelta;
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        skinPosition += weight * (bones[in.boneIndices[influence]] * float4(position, 1.0));
    }
    return model * skinPosition;
}

vertex ShadowVertexOut shadowSkinnedVertex(
    SkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device float4 *bonePivots [[buffer(BufferIndexBonePivots)]])
{
    ShadowVertexOut out;
    float4 world =
        skinnedCasterWorld(in, instances[instanceID].modelMatrix, draw, bones, bonePivots);
    out.position = draw.lightViewProjection * world;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    return out;
}

vertex ShadowVertexOut shadowMorphedSkinnedVertex(
    MorphedSkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]])
{
    ShadowVertexOut out;
    float4 world = morphedCasterWorld(in, instances[instanceID].modelMatrix, bones);
    out.position = draw.lightViewProjection * world;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    return out;
}

vertex ShadowVertexOut shadowTerrainVertex(
    StaticVertexIn in [[stage_in]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]])
{
    ShadowVertexOut out;
    float4 world = draw.modelMatrix * float4(in.position, 1.0);
    out.position = draw.lightViewProjection * world;
    out.texcoord = in.texcoord;
    return out;
}

fragment void shadowAlphaTestFragment(
    ShadowVertexOut in [[stage_in]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]])
{
    float alpha = diffuseMap.sample(trilinear, in.texcoord).a;
    if (alpha < draw.alphaThreshold) {
        discard_fragment();
    }
}

// Paraboloid views of the hemisphere and omni lights
// (docs/skyrim/rendering/shadows.md#the-paraboloid-map). The mapping runs at the vertices only,
// with w at 1, so a triangle keeps straight edges and a straight depth; that is the game's look.
// `lightViewProjection` holds PointShadowParaboloid.shares.

typedef struct
{
    float4 position [[position]];
    /// The forward distance plus 1 unit: what is further behind the plane is cut at each pixel.
    float front [[clip_distance]];
    float2 texcoord [[user(texcoord)]];
    float alpha [[user(alpha)]];
} ParaboloidVertexOut;

static inline ParaboloidVertexOut paraboloidCaster(
    float4 world, float2 texcoord, float vertexAlpha, constant ShadowDrawUniforms &draw)
{
    float3 share = (draw.lightViewProjection * world).xyz;
    float depth = length(share);
    ParaboloidVertexOut out;
    out.position = float4(share.xy / max(depth + share.z, 1e-6), depth, 1.0);
    // The matrix scales by 1 / radius, so its forward row is as long as one unit's share.
    float4x4 shares = draw.lightViewProjection;
    out.front = share.z + length(float3(shares[0].z, shares[1].z, shares[2].z));
    out.texcoord = texcoord * draw.uvScale + draw.uvOffset;
    out.alpha = mix(1.0, vertexAlpha, draw.vertexAlphaShare);
    return out;
}

vertex ParaboloidVertexOut paraboloidStaticVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]])
{
    float4 world = instances[instanceID].modelMatrix * float4(in.position, 1.0);
    return paraboloidCaster(world, in.texcoord, in.color.a, draw);
}

vertex ParaboloidVertexOut paraboloidSkinnedVertex(
    SkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device float4 *bonePivots [[buffer(BufferIndexBonePivots)]])
{
    float4 world =
        skinnedCasterWorld(in, instances[instanceID].modelMatrix, draw, bones, bonePivots);
    return paraboloidCaster(world, in.texcoord, in.color.a, draw);
}

vertex ParaboloidVertexOut paraboloidMorphedSkinnedVertex(
    MorphedSkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]])
{
    float4 world = morphedCasterWorld(in, instances[instanceID].modelMatrix, bones);
    return paraboloidCaster(world, in.texcoord, in.color.a, draw);
}

vertex ParaboloidVertexOut paraboloidTerrainVertex(
    StaticVertexIn in [[stage_in]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]])
{
    return paraboloidCaster(draw.modelMatrix * float4(in.position, 1.0), in.texcoord, 1.0, draw);
}

typedef struct
{
    float4 position [[position]];
    float2 texcoord [[user(texcoord)]];
    float alpha [[user(alpha)]];
} ParaboloidFragmentIn;

fragment void paraboloidAlphaTestFragment(
    ParaboloidFragmentIn in [[stage_in]],
    constant ShadowDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]])
{
    if (diffuseMap.sample(trilinear, in.texcoord).a * in.alpha < draw.alphaThreshold) {
        discard_fragment();
    }
}
