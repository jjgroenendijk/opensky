#include "ShaderCommon.h"

// GPU frustum culling (docs/opensky/rendering/gpu-culling.md). The p-vertex test matches
// `Frustum.intersects`, so the CPU and GPU paths keep the same instances.
static bool cullPlaneKeeps(float4 plane, float3 lower, float3 upper)
{
    float3 farthest = select(lower, upper, plane.xyz >= 0.0);
    return !(dot(plane.xyz, farthest) + plane.w < 0.0);
}

static bool cullBoxKeeps(constant CullParameters &parameters, float4 lower, float4 upper)
{
    if (upper.w <= 0.0) {
        return true;
    }
    for (uint plane = 0; plane < 6; plane++) {
        if (!cullPlaneKeeps(parameters.planes[plane], lower.xyz, upper.xyz)) {
            return false;
        }
    }
    return true;
}

// Mirrors `ReferenceFadeDistances.surfaceDetail`.
static float
cullSurfaceDetail(device const CullInstance &instance, constant CullParameters &parameters)
{
    uint category = uint(instance.boundsMin.w);
    if (category == 0 || instance.boundsMax.w <= 0.0 || parameters.fadeViewer.w <= 0.0) {
        return 0.0;
    }
    float multiplier = 0.0;
    if (category == 4) {
        multiplier = 1.0;
    } else if (category < 6) {
        multiplier = category == 5 ? parameters.fadeScales.z : parameters.fadeScales[category - 1];
    }
    float3 centre = (instance.boundsMin.xyz + instance.boundsMax.xyz) * 0.5;
    float distance = length(centre - parameters.fadeViewer.xyz) * parameters.fadeViewer.w;
    return distance * (multiplier > 0.0 ? 1.0 / multiplier : 0.2) / 7200.0;
}

// Mirrors `ReferenceFadeDistances.step`: 0 whole, up to 1 dissolved, 2 faded out.
static float cullFade(
    device const CullInstance &instance, constant CullParameters &parameters, device float2 &state)
{
    uint category = uint(instance.boundsMin.w);
    if (category == 0 || category > 4 || instance.boundsMax.w <= 0.0 ||
        parameters.fadeViewer.w <= 0.0) {
        return 0.0;
    }
    float multiplier = category == 4 ? 1.0 : parameters.fadeScales[category - 1];
    if (multiplier <= 0.0) {
        return 0.0;
    }
    float3 lower = instance.boundsMin.xyz;
    float3 upper = instance.boundsMax.xyz;
    float radius = length(upper - lower) * 0.5;
    float end = parameters.fadeScales.w - radius;
    if (radius > 0.0001) {
        end = min(end, 10.0 * radius);
    }
    float start = 0.6 * end;
    if (start < 500.0) {
        start = 500.0;
        end = max(1000.0, end);
    }
    if (category == 4) {
        start = 90000.0;
        end = 150000.0;
    }
    float fadeIn = multiplier * (start + 0.3 * (end - start));
    float fadeOut = multiplier * (start + 0.7 * (end - start));
    float distance =
        length((lower + upper) * 0.5 - parameters.fadeViewer.xyz) * parameters.fadeViewer.w;
    float2 current = state;
    if (parameters.advancesFades == 0) {
        if (current.x < 0.0) {
            return distance >= fadeIn ? 2.0 : 0.0;
        }
    } else {
        if (current.x < 0.0) {
            float side = distance >= fadeIn ? 1.0 : 0.0;
            current = float2(side, side);
        }
        if (distance >= fadeOut) {
            current.y = 1.0;
        } else if (distance <= fadeIn) {
            current.y = 0.0;
        }
        float step = max(parameters.fadeSeconds, 0.0);
        current.x = current.y > 0.5 ? min(1.0, current.x + min(step / 2.0, 0.1))
                                    : max(0.0, current.x - min(step / 1.2, 0.1));
        state = current;
    }
    return current.y > 0.5 && current.x >= 1.0 ? 2.0 : current.x;
}

kernel void cullInstances(
    device const CullInstance *instances [[buffer(CullBufferIndexInstances)]],
    constant CullParameters &parameters [[buffer(CullBufferIndexParameters)]],
    device InstanceTransform *output [[buffer(CullBufferIndexOutput)]],
    device atomic_uint *arguments [[buffer(CullBufferIndexArguments)]],
    device atomic_uint *rooms [[buffer(CullBufferIndexRooms)]],
    device float2 *fadeStates [[buffer(CullBufferIndexFadeStates)]],
    uint index [[thread_position_in_grid]])
{
    if (index >= parameters.instanceCount) {
        return;
    }
    device const CullInstance &instance = instances[index];
    // Before any test, so the camera view steps the fade of an instance it does not see.
    float fade = cullFade(instance, parameters, fadeStates[index]);
    if (parameters.roomWordCount > 0 && instance.room != 0xFFFFFFFFu) {
        uint word = instance.room / 32;
        uint bits = word < parameters.roomWordCount
                        ? atomic_load_explicit(&rooms[1 + word], memory_order_relaxed)
                        : 0u;
        if ((bits & (1u << (instance.room % 32))) == 0) {
            atomic_fetch_add_explicit(&rooms[0], 1, memory_order_relaxed);
            return;
        }
    }
    float detail = cullSurfaceDetail(instance, parameters);
    float decalFade = instance.fadesAsDecal != 0 ? saturate((detail - 0.45) / 0.05) : 0.0;
    if (fade > 1.0 || decalFade >= 1.0 ||
        !cullBoxKeeps(parameters, instance.boundsMin, instance.boundsMax) ||
        !cullBoxKeeps(parameters, instance.multiBoundMin, instance.multiBoundMax)) {
        return;
    }
    uint countWord = instance.group * CullConstantArgumentWords + 1;
    uint slot = atomic_fetch_add_explicit(&arguments[countWord], 1, memory_order_relaxed);
    InstanceTransform transform = instance.transform;
    transform.grassParameters.z = decalFade;
    transform.grassParameters.w = fade;
    transform.surfaceFade.x = saturate((detail - 0.09) / 0.01);
    output[instance.outputBase + slot] = transform;
}

// Temporal upscaling motion (docs/opensky/rendering/upscaling.md). Motion is last frame's
// texture coordinate minus this frame's, both without the jitter.
static float2 textureCoordinate(float4 clip)
{
    return clip.xy / clip.w * float2(0.5, -0.5) + 0.5;
}

static float2 motionBetween(float4 currentClip, float4 previousClip)
{
    return textureCoordinate(previousClip) - textureCoordinate(currentClip);
}

// Every pixel moved only by the camera: reproject its depth with last frame's camera.
fragment float2 cameraMotionFragment(
    TextureReadbackVertexOut in [[stage_in]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]],
    depth2d<float, access::read> depth [[texture(TextureIndexDiffuse)]])
{
    uint2 pixel = uint2(in.position.xy);
    float sceneDepth = depth.read(pixel);
    if (sceneDepth < motion.nearDepthLimit) {
        return float2(0.0);
    }
    float2 size = float2(depth.get_width(), depth.get_height());
    float2 ndc = in.position.xy / size * float2(2.0, -2.0) + float2(-1.0, 1.0);
    float4 world = motion.inverseJitteredViewProjection * float4(ndc, sceneDepth, 1.0);
    world /= world.w;
    return motionBetween(motion.viewProjection * world, motion.previousViewProjection * world);
}

struct MotionVertexOut
{
    float4 position [[position]];
    float4 currentClip;
    float4 previousClip;
};

static MotionVertexOut motionVertex(
    float4 world,
    float4 previousWorld,
    constant FrameUniforms &frame,
    constant UpscaleMotionUniforms &motion)
{
    MotionVertexOut out;
    // The jittered matrix the scene pass used, so the depth test matches its surface.
    out.position = frame.viewProjectionMatrix * world;
    out.currentClip = motion.viewProjection * world;
    out.previousClip = motion.previousViewProjection * previousWorld;
    return out;
}

vertex MotionVertexOut staticMotionVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]],
    const device MotionInstance *instances [[buffer(BufferIndexMotionInstances)]])
{
    const device MotionInstance &instance = instances[instanceID];
    float4 local = float4(in.position, 1.0);
    return motionVertex(instance.current * local, instance.previous * local, frame, motion);
}

template <typename Vertex>
static MotionVertexOut skinnedMotionAt(
    float3 position,
    Vertex in,
    const device MotionInstance &instance,
    constant FrameUniforms &frame,
    constant UpscaleMotionUniforms &motion,
    const device matrix_float4x4 *bones,
    const device matrix_float4x4 *previousBones)
{
    float4 local = float4(position, 1.0);
    float4 skinned = 0.0;
    float4 previousSkinned = 0.0;
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        ushort bone = in.boneIndices[influence];
        skinned += weight * (bones[bone] * local);
        previousSkinned += weight * (previousBones[bone] * local);
    }
    return motionVertex(
        instance.current * skinned, instance.previous * previousSkinned, frame, motion);
}

vertex MotionVertexOut skinnedMotionVertex(
    SkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]],
    const device MotionInstance *instances [[buffer(BufferIndexMotionInstances)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device matrix_float4x4 *previousBones [[buffer(BufferIndexPreviousBoneMatrices)]])
{
    return skinnedMotionAt(
        in.position, in, instances[instanceID], frame, motion, bones, previousBones);
}

// A face with a morph: the scene drew it with these deltas, so the depths match.
vertex MotionVertexOut morphedSkinnedMotionVertex(
    MorphedSkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant UpscaleMotionUniforms &motion [[buffer(BufferIndexMotionUniforms)]],
    const device MotionInstance *instances [[buffer(BufferIndexMotionInstances)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device matrix_float4x4 *previousBones [[buffer(BufferIndexPreviousBoneMatrices)]])
{
    return skinnedMotionAt(
        in.position + in.morphPositionDelta, in, instances[instanceID], frame, motion, bones,
        previousBones);
}

fragment float2 objectMotionFragment(MotionVertexOut in [[stage_in]])
{
    return motionBetween(in.currentClip, in.previousClip);
}
