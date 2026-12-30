// Screen-space reflection of lit surfaces: a ray from each shiny pixel steps across the
// screen and takes the lit scene where it hits. It keeps no history
// (docs/skyrim/rendering/game-screen-effects.md#screen-space-reflections).

#include "ShaderCommon.h"
#include "PostEffects.h"

// The game's ray is 0.4 of the screen long: 15 coarse steps, then 16 refine steps.
constant float reflectionRayLength = 0.4;
constant float reflectionThickness = 0.001;
constant float reflectionMaskFloor = 0.00001;

// A point on the screen ray: its texture coordinate and its stored depth.
struct ReflectionPoint
{
    float2 uv;
    float depth;
};

// The screen ray from a pixel: its start and its step per unit of the parameter, with the
// clip w and z interpolated in a straight line on screen, as the rasteriser does.
struct ReflectionRay
{
    float2 uvStart;
    float2 uvStep;
    float2 inverseW;
    float2 depthOverW;
};

static inline ReflectionPoint reflectionPointAt(ReflectionRay ray, float along)
{
    float inverseW = mix(ray.inverseW.x, ray.inverseW.y, along);
    float depthOverW = mix(ray.depthOverW.x, ray.depthOverW.y, along);
    return {ray.uvStart + ray.uvStep * along, depthOverW / inverseW};
}

// Steps the ray. Returns the hit parameter, or -1 when the ray leaves the screen, its
// depth gets smaller, or nothing is hit.
static inline float reflectionHit(ReflectionRay ray, depth2d<float> depth)
{
    float lastMiss = 0.0;
    float lastDepth = reflectionPointAt(ray, 0.0).depth;
    for (int step = 1; step <= 15; ++step) {
        float along = float(step) / 16.0;
        ReflectionPoint point = reflectionPointAt(ray, along);
        if (any(point.uv < 0.0) || any(point.uv > 1.0) || point.depth < lastDepth) {
            return -1.0;
        }
        lastDepth = point.depth;
        float scene = depth.sample(postNearest, point.uv);
        if (scene >= point.depth) {
            lastMiss = along;
            continue;
        }
        float span = (along - lastMiss) / 16.0;
        for (int refine = 1; refine <= 16; ++refine) {
            float inner = lastMiss + span * float(refine);
            ReflectionPoint closer = reflectionPointAt(ray, inner);
            float behind = closer.depth - depth.sample(postNearest, closer.uv);
            if (behind > 0.0 && behind < reflectionThickness) {
                return inner;
            }
        }
        return -1.0;
    }
    return -1.0;
}

// The ray of a pixel, or false when the reflection points at the camera, or up or down
// the screen the wrong way.
static inline bool reflectionRay(
    PostPixel pixel, float3 normal, constant PostEffectUniforms &post, thread ReflectionRay &ray)
{
    float3 camera = post.camera.xyz;
    float3 view = normalize(pixel.world - camera);
    float3 forward = normalize(postWorldPosition(float2(0.5), 0.5, post) - camera);
    float3 reflected = reflect(view, normal);
    if (dot(reflected, forward) <= 0.0) {
        return false;
    }
    float reach = max(distance(pixel.world, camera), 1.0);
    float4 start = post.viewProjection * float4(pixel.world, 1.0);
    float4 end = post.viewProjection * float4(pixel.world + reflected * reach, 1.0);
    if (start.w <= 0.0 || end.w <= 0.0) {
        return false;
    }
    float2 uvStart = float2(start.x, -start.y) / start.w * 0.5 + 0.5;
    float2 uvEnd = float2(end.x, -end.y) / end.w * 0.5 + 0.5;
    float2 across = uvEnd - uvStart;
    float length = metal::length(across);
    // The game traces only rays that move up the screen.
    if (length < 1.0e-5 || across.y > 0.0) {
        return false;
    }
    // Parameter 1 is the end of the 0.4-screen ray; w and z stay straight on screen.
    float scale = reflectionRayLength / length;
    float2 inverseW = float2(1.0 / start.w, mix(1.0 / start.w, 1.0 / end.w, scale));
    float2 depthOverW = float2(start.z / start.w, mix(start.z / start.w, end.z / end.w, scale));
    ray = {uvStart, across * scale, inverseW, depthOverW};
    return true;
}

// Writes the weighted reflected colour.
kernel void reflectionTrace(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> scene [[texture(PostComputeTextureIndexScene)]],
    texture2d<float> normals [[texture(PostComputeTextureIndexNormal)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    uint2 size = uint2(output.get_width(), output.get_height());
    if (any(gid >= size)) {
        return;
    }
    float2 texel = 1.0 / float2(size);
    float2 uv = (float2(gid) + 0.5) * texel;
    float stored = depth.sample(postNearest, uv);
    float mask = postReflectionMask(scene.sample(postNearest, uv).a);
    if (stored >= 1.0 || mask < reflectionMaskFloor) {
        output.write(float4(0.0), gid);
        return;
    }
    PostPixel pixel = {uv, texel, float2(gid) + 0.5, stored, postWorldPosition(uv, stored, post)};
    float3 colour = 0.0;
    ReflectionRay ray;
    uint2 normalPixel = uint2(uv * float2(normals.get_width(), normals.get_height()));
    if (reflectionRay(pixel, normals.read(normalPixel).xyz, post, ray)) {
        float along = reflectionHit(ray, depth);
        if (along > 0.0) {
            float2 hit = ray.uvStart + ray.uvStep * along;
            float2 edge = min(2.0 * abs(hit - 0.5), 1.0);
            float fade = (1.0 - edge.x * edge.x) * (1.0 - edge.y * edge.y);
            float weight = max(1.0 - length(hit - uv) / reflectionRayLength, 0.0) * mask * fade;
            colour = scene.sample(postLinear, hit).rgb * weight;
        }
    }
    output.write(float4(colour, 1.0), gid);
}
