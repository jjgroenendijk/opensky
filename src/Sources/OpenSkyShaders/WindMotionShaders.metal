#include "GrassWind.h"
#include "TreeWind.h"

// Motion of wind-moved vertices for the temporal path (docs/opensky/rendering/upscaling.md): a tree
// or a grass blade is drawn again with this frame's and last frame's wind, so its leaves carry
// their own motion instead of the camera's. Motion is last frame's texture coordinate minus
// this frame's, both without the jitter. Alpha-tested like the scene, so a cut-out texel keeps
// the motion of the surface behind it.

struct WindMotionVertexOut
{
    float4 position [[position]];
    float4 currentClip;
    float4 previousClip;
    float2 texcoord;
    float alphaScale [[flat]];
    float alphaThreshold [[flat]];
};

static float2 windMotionTexture(float4 clip)
{
    return clip.xy / clip.w * float2(0.5, -0.5) + 0.5;
}

static WindMotionVertexOut windMotionOut(
    float4 current,
    float4 previous,
    constant FrameUniforms &frame,
    constant UpscaleMotionUniforms &motion)
{
    WindMotionVertexOut out;
    // The jittered matrix the scene pass used, so the depth test matches its surface.
    out.position = frame.viewProjectionMatrix * current;
    out.currentClip = motion.viewProjection * current;
    out.previousClip = motion.previousViewProjection * previous;
    return out;
}

vertex WindMotionVertexOut treeMotionVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]])
{
    const device InstanceTransform &instance = instances[instanceID];
    float3 origin = instance.modelMatrix[3].xyz;
    float3 now = treeWindOffsetAt(
        in.position, in.normal, in.color.a, origin, draw.windMotion, frame.treeWind.xy,
        frame.treeWind.z, frame.cameraPosition);
    float3 before = treeWindOffsetAt(
        in.position, in.normal, in.color.a, origin, draw.windMotion, motion.previousTreeWind.xy,
        motion.previousTreeWind.z, frame.cameraPosition);
    float4 current = instance.modelMatrix * float4(in.position + now, 1.0);
    float4 previous = instance.modelMatrix * float4(in.position + before, 1.0);
    WindMotionVertexOut out = windMotionOut(current, previous, frame, motion);
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    // A leaf shape's vertex alpha is its wind weight, not opacity (staticMeshVertex).
    out.alphaScale = (draw.windMotion.w > 0.0 ? 1.0 : in.color.a) * draw.materialAlpha;
    out.alphaThreshold = draw.alphaThreshold;
    return out;
}

/// A skinned tree's vertex in model space at `time`: each bone's wind turn about its pivot,
/// then the leaf offset, as skinnedMeshVertex places it.
static float3 skinnedTreePosition(
    SkinnedVertexIn in,
    const device matrix_float4x4 *bones,
    const device float4 *bonePivots,
    float4x4 model,
    constant DrawUniforms &draw,
    float2 dampen,
    float time,
    float3 camera)
{
    uint moving = treeMovingBones(draw.treeBoneAmplitude, draw.treeBoneShare, model, camera);
    float3 skinned = 0.0;
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        uint index = in.boneIndices[influence];
        float3 position = (bones[index] * float4(in.position, 1.0)).xyz;
        if (moving > 0 && weight > 0.0) {
            treeBoneChain(
                index, position, bonePivots, moving, model, draw.treeBoneAmplitude,
                draw.treeBoneFrequency, time);
        }
        skinned += weight * position;
    }
    return skinned + treeWindOffsetAt(
                         in.position, in.normal, in.color.a, model[3].xyz, draw.windMotion, dampen,
                         time, camera);
}

vertex WindMotionVertexOut skinnedTreeMotionVertex(
    SkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device float4 *bonePivots [[buffer(BufferIndexBonePivots)]])
{
    float4x4 model = instances[instanceID].modelMatrix;
    float3 now = skinnedTreePosition(
        in, bones, bonePivots, model, draw, frame.treeWind.xy, frame.treeWind.z,
        frame.cameraPosition);
    float3 before = skinnedTreePosition(
        in, bones, bonePivots, model, draw, motion.previousTreeWind.xy, motion.previousTreeWind.z,
        frame.cameraPosition);
    WindMotionVertexOut out =
        windMotionOut(model * float4(now, 1.0), model * float4(before, 1.0), frame, motion);
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    out.alphaScale = (draw.windMotion.w > 0.0 ? 1.0 : in.color.a) * draw.materialAlpha;
    out.alphaThreshold = draw.alphaThreshold;
    return out;
}

vertex WindMotionVertexOut grassMotionVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant GrassDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]])
{
    const device InstanceTransform &instance = instances[instanceID];
    float4 world = instance.modelMatrix * float4(in.position, 1.0);
    float4 current = world;
    current.xy +=
        grassWindBend(world.xyz, in.color.a, instance, frame.animationTime, frame.grassWind);
    float4 previous = world;
    previous.xy += grassWindBend(
        world.xyz, in.color.a, instance, motion.previousAnimationTime, motion.previousGrassWind);
    WindMotionVertexOut out = windMotionOut(current, previous, frame, motion);
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    // Grass vertex alpha is the wind weight, not opacity (grassFragment).
    out.alphaScale = draw.materialAlpha * grassDistanceFade(current.xyz, frame);
    out.alphaThreshold = draw.alphaThreshold;
    return out;
}

fragment float2 windMotionFragment(WindMotionVertexOut in [[stage_in]])
{
    return windMotionTexture(in.previousClip) - windMotionTexture(in.currentClip);
}

fragment float2 windMotionAlphaFragment(
    WindMotionVertexOut in [[stage_in]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]])
{
    constexpr sampler trilinear(
        filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
    float alpha = diffuseMap.sample(trilinear, in.texcoord).a * in.alphaScale;
    if (alpha < in.alphaThreshold) {
        discard_fragment();
    }
    return windMotionTexture(in.previousClip) - windMotionTexture(in.currentClip);
}
