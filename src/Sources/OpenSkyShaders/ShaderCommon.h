// Helpers and vertex structs every shader file shares. Vertex layout comes from
// ShaderTypes.h attribute enums and StaticVertexLayout.vertexDescriptor().

#pragma once

#include <metal_raytracing>
#include <metal_stdlib>
#include <simd/simd.h>

#import "../OpenSkyShaderTypes/ShaderTypes.h"

using namespace metal;

// The game shades in gamma space: weather, cell, and light colours are gamma values.
// A lit pixel is gamma albedo times gamma light, so the linear result is
// linear albedo times the light made linear (docs/skyrim/rendering/surface-shading.md#gamma).
static inline float3 toGamma(float3 linearColour)
{
    return pow(max(linearColour, 0.0), 1.0 / 2.2);
}

static inline float3 toLinear(float3 gamma)
{
    return pow(max(gamma, 0.0), 2.2);
}

// The game mixes a translucent surface with the colour behind it as stored, gamma-space
// values (docs/skyrim/rendering/image-space.md#blending). The target holds linear colour, so a
// translucent pipeline reads the colour behind and mixes after the 1/2.2 power.
static inline float4 gammaBlend(float4 source, float4 behind)
{
    float3 mixed = mix(toGamma(behind.rgb), toGamma(source.rgb), source.a);
    return float4(toLinear(mixed), source.a + behind.a * (1.0 - source.a));
}

// The game adds stored values too, so the sum needs the colour behind it as well
// (docs/skyrim/rendering/effect-shapes.md#the-blend).
static inline float3 gammaAdd(float3 source, float alpha, float3 behind)
{
    return toLinear(toGamma(behind) + toGamma(source) * alpha);
}

// The number in the file of a texel that its sRGB texture format made linear.
static inline float3 storedTexel(float3 texel)
{
    float3 curve = 1.055 * pow(max(texel, 0.0031308), 1.0 / 2.4) - 0.055;
    return select(curve, texel * 12.92, texel <= 0.0031308);
}

// The game's rule: the mean of the six colours, plus each normal part times half of the
// pair's second colour less its first, in file order (docs/skyrim/rendering/surface-shading.md).
static inline float3 directionalAmbient(float3 normal, constant FrameUniforms &frame)
{
    float3 positiveX = frame.directionalAmbientPositiveX;
    float3 negativeX = frame.directionalAmbientNegativeX;
    float3 positiveY = frame.directionalAmbientPositiveY;
    float3 negativeY = frame.directionalAmbientNegativeY;
    float3 positiveZ = frame.directionalAmbientPositiveZ;
    float3 negativeZ = frame.directionalAmbientNegativeZ;
    float3 mean = (positiveX + negativeX + positiveY + negativeY + positiveZ + negativeZ) / 6.0;
    return mean + normal.x * (negativeX - positiveX) * 0.5 +
           normal.y * (negativeY - positiveY) * 0.5 + normal.z * (negativeZ - positiveZ) * 0.5;
}

// The game shades in gamma space, so a vertex colour multiplies a gamma value. Raising
// it to 2.2 gives the same product on the linear samples
// (docs/skyrim/rendering/surface-shading.md).
static inline float3 linearVertexColour(float3 colour, constant FrameUniforms &frame)
{
    bool gamma = (frame.shadingTerms & uint(ShadingTermVertexColorGamma)) != 0;
    return gamma ? pow(max(colour, 0.0), 2.2) : colour;
}

static inline float3 baseAmbient(constant FrameUniforms &frame)
{
    return (frame.shadingTerms & uint(ShadingTermBaseAmbient)) != 0 ? frame.ambientColor : 0.0;
}

// The shadow lights' views (docs/skyrim/rendering/shadows.md#point-light-shadows). The paraboloid
// mapping matches PointShadowParaboloid.swift, a spot's view and cone PointShadowShape.swift.
struct PointShadows
{
    float4 low;
    float4 high;
};

constant PointShadows pointShadowsLit = {float4(1.0), float4(1.0)};

static inline float pointShadowAt(PointShadows shadows, uint index)
{
    return index < 4 ? shadows.low[index] : shadows.high[min(index, 7u) - 4];
}

// Past its radius a light adds nothing, so its shadow and its highlight are not worked out.
static inline bool isPastRadius(PointLightUniform light, float distanceToLight)
{
    return distanceToLight >= light.positionRadius.w;
}

// The points one shadow test reads (docs/skyrim/rendering/shadows.md#the-test), spread evenly
// over a square from -1 to 1. The places are OpenSky's (docs/opensky/unverified-values.md).
constant uint shadowPointCount = 16;
constant float shadowPointReach = 4.0;

static inline float2 shadowPoint(uint index)
{
    return fract(0.5 + float(index) * float2(0.7548777, 0.5698403)) * 2.0 - 1.0;
}

// The lit share at `uv`; `reach` and `shift` are in UV, and a reach of 0 reads one point.
static inline float filteredShadow(
    depth2d_array<float> map,
    sampler compare,
    float2 uv,
    uint slice,
    float depth,
    float reach,
    float shift)
{
    if (reach <= 0.0) {
        return map.sample_compare(compare, uv, slice, depth);
    }
    float lit = 0.0;
    for (uint index = 0; index < shadowPointCount; ++index) {
        lit += map.sample_compare(compare, uv + shadowPoint(index) * reach + shift, slice, depth);
    }
    return lit / float(shadowPointCount);
}

// Depth runs 0 at the near plane to 1 at the far one, as the perspective view stores it.
static inline float pointShadowCompare(
    float2 ndc,
    float distanceAlong,
    uint slice,
    PointLightUniform light,
    depth2d_array<float> map,
    sampler compare)
{
    float near = light.shadow.y;
    float far = light.shadow.z;
    float distance = max(distanceAlong, near);
    if (distance >= far) {
        return 1.0;
    }
    float2 uv = ndc * float2(0.5, -0.5) + 0.5;
    float depth = far / (far - near) * (1.0 - near / distance) - light.shadowCone.z;
    float reach = shadowPointReach / float(map.get_width());
    return filteredShadow(map, compare, uv, slice, depth, reach, 0.0);
}

// A spot lights only its cone, 1 - r^e with r the tangent off the axis over the tangent of
// the half angle; behind it nothing is lit.
static inline float
spotShadowFactor(float3 offset, PointLightUniform light, depth2d_array<float> map, sampler compare)
{
    float3 forward = light.shadowAxis.xyz;
    float along = dot(offset, forward);
    if (along <= 0.0) {
        return 0.0;
    }
    float3 worldUp = abs(forward.z) < 0.99 ? float3(0.0, 0.0, 1.0) : float3(0.0, 1.0, 0.0);
    float3 right = normalize(cross(forward, worldUp));
    float3 up = cross(right, forward);
    float2 across = float2(dot(offset, right), dot(offset, up)) / along;
    float ratio = length(across) / max(light.shadowCone.x, 1e-6);
    if (ratio > 1.0) {
        return 0.0;
    }
    float edge = 1.0 - pow(ratio, light.shadowCone.y);
    if (light.shadow.x < 0.0 || along <= light.shadow.y) {
        return edge;
    }
    float2 ndc = across / max(light.shadowCone.x, 1e-6);
    return edge * pointShadowCompare(ndc, along, uint(light.shadow.x), light, map, compare);
}

// More than 1 unit behind the light's plane a hemisphere light lights fully, and an omni light
// has a second view in the lower half.
static inline float paraboloidShadowFactor(
    float3 offset, PointLightUniform light, depth2d_array<float> map, sampler compare)
{
    float3 up = light.shadowUp.xyz;
    float3 right = cross(light.shadowAxis.xyz, up);
    float along = dot(offset, light.shadowAxis.xyz);
    bool behind = along < -1.0;
    bool omni = light.shadowAxis.w == 0.0;
    float reach = length(offset);
    if (light.shadow.x < 0.0 || (behind && !omni) || reach <= 0.0) {
        return 1.0;
    }
    float2 across = float2(dot(offset, right) * (behind ? -1.0 : 1.0), dot(offset, up));
    float2 place = across / max(reach + (behind ? -along : along), 1e-6);
    float2 uv = saturate(place * float2(0.5, -0.5) + 0.5);
    if (omni) {
        uv.y = uv.y * 0.5 + (behind ? 0.5 : 0.0);
    }
    float radius = max(light.positionRadius.w, 1e-6);
    float depth = saturate(reach / radius) - light.shadowCone.z;
    float texels = shadowPointReach / float(map.get_width());
    float lit = 0.0;
    for (uint index = 0; index < shadowPointCount; ++index) {
        float2 at = uv + shadowPoint(index) * texels;
        // A point must not read the other view's half of the layer.
        at.y = omni && (at.y > 0.5) != behind ? uv.y : at.y;
        lit += map.sample_compare(compare, at, uint(light.shadow.x), depth);
    }
    return lit / float(shadowPointCount);
}

// With `testsDepth` false, as for a draw that receives no shadows, only the spot's cone applies.
static inline float pointShadowShapeFactor(
    float3 worldPosition,
    PointLightUniform light,
    depth2d_array<float> map,
    sampler compare,
    bool testsDepth)
{
    if (!testsDepth) {
        light.shadow.x = -1.0;
    }
    float3 offset = worldPosition - light.positionRadius.xyz;
    if (light.shadowAxis.w == 2.0) {
        return spotShadowFactor(offset, light, map, compare);
    }
    return paraboloidShadowFactor(offset, light, map, compare);
}

// A shadow light fades out with the receiver's distance from the camera: 1 - (d / D)^16.
static inline float pointShadowFactor(
    float3 worldPosition,
    float3 cameraPosition,
    PointLightUniform light,
    depth2d_array<float> map,
    sampler compare,
    bool testsDepth)
{
    if (isPastRadius(light, distance(worldPosition, light.positionRadius.xyz))) {
        return 1.0;
    }
    float shadowDistance = light.shadowCone.w;
    // Most lights: no view, no cone, and no fade, so nothing takes their light away.
    if (light.shadow.x < 0.0 && light.shadowAxis.w != 2.0 && shadowDistance <= 0.0) {
        return 1.0;
    }
    float lit = pointShadowShapeFactor(worldPosition, light, map, compare, testsDepth);
    if (shadowDistance <= 0.0) {
        return lit;
    }
    float share = saturate(distance(worldPosition, cameraPosition) / shadowDistance);
    return lit * (1.0 - pow(share, 16.0));
}

static inline PointShadows pointShadowsAt(
    float3 worldPosition,
    float3 cameraPosition,
    const device PointLightUniform *lights,
    uint count,
    depth2d_array<float> map,
    sampler compare,
    bool testsDepth = true)
{
    PointShadows shadows = pointShadowsLit;
    for (uint index = 0; index < min(count, 8u); ++index) {
        float lit = pointShadowFactor(
            worldPosition, cameraPosition, lights[index], map, compare, testsDepth);
        if (index < 4) {
            shadows.low[index] = lit;
        } else {
            shadows.high[index - 4] = lit;
        }
    }
    return shadows;
}

static inline float3 pointLighting(
    float3 worldPosition,
    float3 normal,
    const device PointLightUniform *lights,
    uint count,
    PointShadows shadows = pointShadowsLit)
{
    float3 sum = 0.0;
    for (uint index = 0; index < count; ++index) {
        float3 toLight = lights[index].positionRadius.xyz - worldPosition;
        float distanceToLight = length(toLight);
        if (isPastRadius(lights[index], distanceToLight)) {
            continue;
        }
        float radius = max(lights[index].positionRadius.w, 0.0001);
        float reach = saturate(distanceToLight / radius);
        float attenuation = 1.0 - reach * reach;
        float lambert = saturate(dot(normal, toLight / max(distanceToLight, 0.0001)));
        sum +=
            lights[index].colorFalloff.rgb * attenuation * lambert * pointShadowAt(shadows, index);
    }
    return sum;
}

// Ray-traced sun shadows (docs/opensky/rendering/ray-traced-shadows.md). Both constants are
// optional, so every pipeline that does not define them compiles as before.
constant bool rayTracedShadowsValue [[function_constant(FunctionConstantRayTracedShadows)]];
constant bool rayTracedShadows =
    is_function_constant_defined(rayTracedShadowsValue) && rayTracedShadowsValue;
constant bool rayShadowViewValue [[function_constant(FunctionConstantRayShadowView)]];
constant bool rayShadowView =
    is_function_constant_defined(rayShadowViewValue) && rayShadowViewValue;
constant float rayShadowMaxDistance = 16384.0;
constant float rayShadowOriginOffset = 2.0;

// 1 when nothing lies between the point and the sun, else 0.
static inline float rayTracedSunShadow(
    float3 worldPosition,
    float3 normal,
    constant FrameUniforms &frame,
    raytracing::instance_acceleration_structure scene)
{
    raytracing::ray ray(
        worldPosition + normal * rayShadowOriginOffset, -frame.sunDirection, 0.0,
        rayShadowMaxDistance);
    raytracing::intersector<raytracing::instancing> intersector;
    intersector.accept_any_intersection(true);
    auto hit = intersector.intersect(ray, scene);
    return hit.type == raytracing::intersection_type::none ? 1.0 : 0.0;
}

// Which cascade shades a receiver, or -1 past the last one. The shadowCascade debug channel
// shows the same choice.
static inline int sunShadowCascadeIndex(float3 worldPosition, constant FrameUniforms &frame)
{
    float viewDepth = dot(worldPosition - frame.cameraPosition, frame.cameraForward);
    for (int cascade = 0; cascade < ShadowConstantCascadeCount; ++cascade) {
        if (viewDepth <= frame.shadowCascadeSplits[cascade]) {
            return cascade;
        }
    }
    return -1;
}

// 0 where the receiver reads `cascade` alone, rising to 1 where the next one takes over.
static inline float
sunShadowOverlap(float3 worldPosition, int cascade, constant FrameUniforms &frame)
{
    if (cascade < 0 || cascade + 1 >= ShadowConstantCascadeCount) {
        return 0.0;
    }
    float viewDepth = dot(worldPosition - frame.cameraPosition, frame.cameraForward);
    float end = frame.shadowCascadeSplits[cascade];
    return smoothstep(end - frame.shadowCascadeOverlap, end, viewDepth);
}

// The lit share in one cascade; 1 outside its map.
static inline float cascadeShadowFactor(
    float3 worldPosition,
    int cascade,
    float bias,
    float reach,
    constant FrameUniforms &frame,
    depth2d_array<float> shadowMap,
    sampler shadowSampler)
{
    float3 place = (frame.shadowViewProjections[cascade] * float4(worldPosition, 1.0)).xyz;
    if (any(abs(place.xy) > 1.0) || place.z < 0.0 || place.z > 1.0) {
        return 1.0;
    }
    float2 uv = place.xy * float2(0.5, -0.5) + 0.5;
    float depth = place.z - bias;
    return filteredShadow(shadowMap, shadowSampler, uv, cascade, depth, reach, 0.0);
}

// The lit share in the receiver's own actor's map. `focusSlot` is that map's number plus 1, or 0
// for a surface with none (docs/skyrim/rendering/shadows.md#the-actors-own-map).
static inline float focusShadowFactor(
    float3 worldPosition,
    uint focusSlot,
    bool firstCascade,
    constant FrameUniforms &frame,
    depth2d_array<float> auxiliary,
    sampler shadowSampler)
{
    if (focusSlot == 0 || focusSlot > frame.focusShadowCount) {
        return 1.0;
    }
    uint view = focusSlot - 1;
    float3 place = (frame.focusShadowViewProjections[view] * float4(worldPosition, 1.0)).xyz;
    if (any(abs(place.xy) > 1.0) || place.z < 0.0 || place.z > 1.0) {
        return 1.0;
    }
    float2 uv = (place.xy * float2(0.5, -0.5) + 0.5) * frame.focusShadowExtents[view];
    float depth = place.z - (firstCascade ? 0.0135 : 0.015);
    float texel = 1.0 / float(auxiliary.get_width());
    float lit = filteredShadow(
        auxiliary, shadowSampler, uv, view, depth, shadowPointReach * texel, 2.0 * texel);
    return mix(1.0, lit, frame.focusShadowStrengths[view]);
}

// The sun's lit share of one receiver (docs/skyrim/rendering/shadows.md#the-mask).
static inline float sunShadowFactor(
    float3 worldPosition,
    uint focusSlot,
    constant FrameUniforms &frame,
    depth2d_array<float> shadowMap,
    depth2d_array<float> auxiliary,
    sampler shadowSampler)
{
    int cascade = frame.shadowsEnabled == 0 ? -1 : sunShadowCascadeIndex(worldPosition, frame);
    if (cascade < 0) {
        return 1.0;
    }
    float reach = float(frame.shadowSampleRadius) * frame.shadowInverseResolution;
    float lit = cascadeShadowFactor(
        worldPosition, cascade, frame.shadowCascadeBiases[cascade], reach, frame, shadowMap,
        shadowSampler);
    float overlap = sunShadowOverlap(worldPosition, cascade, frame);
    if (overlap > 0.0) {
        float next = cascadeShadowFactor(
            worldPosition, cascade + 1, frame.shadowCascadeBiases[cascade + 1], reach, frame,
            shadowMap, shadowSampler);
        lit = mix(lit, next, overlap);
    }
    bool firstCascade = cascade == 0 && overlap <= 0.0;
    lit = min(
        lit,
        focusShadowFactor(worldPosition, focusSlot, firstCascade, frame, auxiliary, shadowSampler));
    float far = distance(worldPosition, frame.cameraPosition) / max(frame.shadowDistance, 1.0);
    return mix(1.0, lit, 1.0 - pow(saturate(far), 16.0));
}

// x: how far between fog near and far, 0 to 1. y: how much fog covers the point.
static inline float2 fogAtDistance(float distanceToCamera, constant FrameUniforms &frame)
{
    if (frame.fogEnabled == 0) {
        return 0.0;
    }
    float range = max(frame.fogDistances.y - frame.fogDistances.x, 0.0001);
    float linear = saturate((distanceToCamera - frame.fogDistances.x) / range);
    float amount = min(pow(linear, max(frame.fogDistances.z, 0.01)), frame.fogDistances.w);
    return float2(linear, saturate(amount));
}

// The game fogs an opaque pixel by its linear depth, and a blended shape by the length of
// its clip-space position, which grows toward the screen edges (docs/skyrim/sky/weather.md#fog).
static inline float2 fogAt(float3 worldPosition, constant FrameUniforms &frame)
{
    return fogAtDistance(dot(worldPosition - frame.cameraPosition, frame.cameraForward), frame);
}

static inline float2 blendedFogAt(float3 worldPosition, constant FrameUniforms &frame)
{
    return fogAtDistance(length(frame.viewProjectionMatrix * float4(worldPosition, 1.0)), frame);
}

static inline float3 mixFog(float3 color, float2 fog, constant FrameUniforms &frame)
{
    // The fog amount also picks the colour between near and far, as in the game.
    float3 fogColor = mix(frame.fogNearColor, frame.fogFarColor, fog.y);
    // The game mixes in gamma space; the fog colour is a gamma value.
    return toLinear(mix(toGamma(color), fogColor, fog.y));
}

static inline float3 applyFog(float3 color, float3 worldPosition, constant FrameUniforms &frame)
{
    return mixFog(color, fogAt(worldPosition, frame), frame);
}

static inline float3
applyBlendedFog(float3 color, float3 worldPosition, constant FrameUniforms &frame)
{
    return mixFog(color, blendedFogAt(worldPosition, frame), frame);
}

// The game's lighting shader ends by scaling the fogged colour by 1/1.2 in its gamma values
// and clamping each channel to 1, before any frame-wide step
// (docs/skyrim/rendering/surface-shading.md).
constant float litOutputScale = 0.8333333;

static inline float3 clampLitOutput(float3 color, float scale = litOutputScale)
{
    return min(color * pow(scale, 2.2), float3(1.0));
}

// An additive colour adds to what is behind it, which the fog already covers, so the
// fog only takes the added light away.
static inline float3
applyAdditiveFog(float3 color, float3 worldPosition, constant FrameUniforms &frame)
{
    return color * (1.0 - blendedFogAt(worldPosition, frame).y);
}

typedef struct
{
    float3 position [[attribute(VertexAttributePosition)]];
    float3 normal [[attribute(VertexAttributeNormal)]];
    float2 texcoord [[attribute(VertexAttributeTexcoord)]];
    float4 color [[attribute(VertexAttributeColor)]];
} StaticVertexIn;

typedef struct
{
    float4 position [[position]];
    float3 normal;
    float3 worldPosition;
    float2 texcoord;
    float4 color;
    /// Model-to-world rotation columns, for model-space normal maps.
    float3 basisX;
    float3 basisY;
    float3 basisZ;
    /// InstanceTransform.instanceColor: a static's emittance, alpha 1 when set.
    float4 instanceColor [[flat]];
    /// InstanceTransform.grassParameters.w on a mesh: 0 drawn whole, 1 faded out.
    float fadeOut [[flat]];
    /// InstanceTransform.grassParameters.z on a mesh: how much an effect draw dims, 0 none.
    float dimmed [[flat]];
    /// InstanceTransform.grassParameters.xy on a mesh: the holes reference, 0 to 1, and the
    /// holes texture slot plus 1, or 0 when no membrane cuts holes in it.
    float2 holes [[flat]];
    /// 1 less InstanceTransform.surfaceFade.x: the share of the highlight left.
    float highlight [[flat]];
    /// InstanceTransform.surfaceFade.y: its actor's focus shadow plus 1, or 0.
    uint focusSlot [[flat]];
} StaticVertexOut;

typedef struct
{
    float3 position [[attribute(VertexAttributePosition)]];
    float3 normal [[attribute(VertexAttributeNormal)]];
    float2 texcoord [[attribute(VertexAttributeTexcoord)]];
    float4 color [[attribute(VertexAttributeColor)]];
    float4 boneWeights [[attribute(VertexAttributeBoneWeights)]];
    ushort4 boneIndices [[attribute(VertexAttributeBoneIndices)]];
} SkinnedVertexIn;

typedef struct
{
    float3 position [[attribute(VertexAttributePosition)]];
    float3 normal [[attribute(VertexAttributeNormal)]];
    float2 texcoord [[attribute(VertexAttributeTexcoord)]];
    float4 color [[attribute(VertexAttributeColor)]];
    float4 boneWeights [[attribute(VertexAttributeBoneWeights)]];
    ushort4 boneIndices [[attribute(VertexAttributeBoneIndices)]];
    float3 morphPositionDelta [[attribute(VertexAttributeMorphPositionDelta)]];
    float3 morphNormalDelta [[attribute(VertexAttributeMorphNormalDelta)]];
} MorphedSkinnedVertexIn;

// Fullscreen triangle output for the sky and the image-space passes.
typedef struct
{
    float4 position [[position]];
    float2 uv;
} SkyVertexOut;

// Pixel-exact fullscreen triangle for passes that read one texel per pixel.
struct TextureReadbackVertexOut
{
    float4 position [[position]];
};
