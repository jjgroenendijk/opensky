// Screen-space reflection of lit surfaces: a ray from each shiny pixel steps across the
// screen, takes the lit scene where it hits, and blends with last frame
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

// Last frame's reflection at this world position, weighted as in the game.
static inline float3 reflectionBlend(
    float3 current,
    float mask,
    float3 world,
    texture2d<float> history,
    constant PostEffectUniforms &post)
{
    if (post.reflection.x < 0.5) {
        return current;
    }
    float4 clip = post.previousViewProjection * float4(world, 1.0);
    if (clip.w <= 0.0) {
        return current;
    }
    float2 uv = float2(clip.x, -clip.y) / clip.w * 0.5 + 0.5;
    if (any(uv < 0.0) || any(uv > 1.0)) {
        return current;
    }
    float4 previous = history.sample(postLinear, uv);
    if (previous.a < 0.5) {
        return current;
    }
    float near = post.reflection.y;
    float far = post.reflection.z;
    float3 forward = normalize(postWorldPosition(float2(0.5), 0.5, post) - post.camera.xyz);
    float viewDepth = dot(world - post.camera.xyz, forward);
    float distanceWeight = clamp(250.0 * (viewDepth - near) / (far - near), 0.1, 0.95);
    float weight = saturate((0.95 - 0.85 * mask) * distanceWeight * post.reflection.w);
    return mix(current, previous.rgb, weight);
}

// Writes the weighted reflected colour, and alpha 1 where the history may be read.
kernel void reflectionTrace(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> scene [[texture(PostComputeTextureIndexScene)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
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
    colour = reflectionBlend(colour, mask, pixel.world, history, post);
    output.write(float4(colour, 1.0), gid);
}
