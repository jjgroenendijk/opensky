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

// Depth runs 0 at the near plane to 1 at the far one; the bias is taken off the distance.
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
    float distance = max(distanceAlong - light.shadowCone.z, near);
    if (distance >= far) {
        return 1.0;
    }
    float2 uv = ndc * float2(0.5, -0.5) + 0.5;
    float depth = far / (far - near) * (1.0 - near / distance);
    return map.sample_compare(compare, uv, slice, depth);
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

// The game's rule reads one texel, without smoothing. More than 1 unit behind the light's plane
// a hemisphere light lights fully, and an omni light has a second view in the lower half.
static inline float
paraboloidShadowFactor(float3 offset, PointLightUniform light, depth2d_array<float> map)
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
    uint2 size = uint2(map.get_width(), map.get_height());
    float stored = map.read(min(uint2(uv * float2(size)), size - 1), uint(light.shadow.x));
    float radius = max(light.positionRadius.w, 1e-6);
    return stored >= saturate(reach / radius) - light.shadowCone.z / radius ? 1.0 : 0.0;
}

// With `testsDepth` false, as for a draw that receives no shadows, only the spot's cone applies.
static inline float pointShadowShapeFactor(
    float3 worldPosition,
    float3 normal,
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
        return spotShadowFactor(offset + normal * light.shadow.w, light, map, compare);
    }
    return paraboloidShadowFactor(offset, light, map);
}

// A shadow light fades out with the receiver's distance from the camera: 1 - (d / D)^16.
static inline float pointShadowFactor(
    float3 worldPosition,
    float3 normal,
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
    float lit = pointShadowShapeFactor(worldPosition, normal, light, map, compare, testsDepth);
    if (shadowDistance <= 0.0) {
        return lit;
    }
    float share = saturate(distance(worldPosition, cameraPosition) / shadowDistance);
    return lit * (1.0 - pow(share, 16.0));
}

static inline PointShadows pointShadowsAt(
    float3 worldPosition,
    float3 normal,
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
            worldPosition, normal, cameraPosition, lights[index], map, compare, testsDepth);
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

// Receiver-side depth-compare bias (NDC z). Trims residual self-shadow acne
// the raster depth bias leaves behind; kept small to avoid peter-panning.
constant float shadowReceiverBias = 0.0015;

// Which cascade shades a receiver, or -1 when it lies beyond the last one.
// Mirrors ShadowCascadeMath.cascadeIndex verbatim. Shared by sunShadowFactor
// and the shadowCascade debug channel, so the picture the debug view draws is
// the cascade the shading actually used.
static inline int sunShadowCascadeIndex(float3 worldPosition, constant FrameUniforms &frame)
{
    float viewDepth = dot(worldPosition - frame.cameraPosition, frame.cameraForward);
    if (viewDepth > frame.shadowCascadeSplits[ShadowConstantCascadeCount - 1]) {
        return -1;
    }
    int cascade = ShadowConstantCascadeCount - 1;
    for (int slot = ShadowConstantCascadeCount - 1; slot >= 0; --slot) {
        if (viewDepth <= frame.shadowCascadeSplits[slot]) {
            cascade = slot;
        }
    }
    return cascade;
}

// Sun-shadow attenuation from the cascades. Returns 1.0 (lit) when the point is
// outside every cascade map. PCF radius comes from FrameUniforms.shadowSampleRadius
// (0 = 1 tap, 1 = 3x3).
static inline float cascadeShadowFactor(
    float3 worldPosition,
    constant FrameUniforms &frame,
    depth2d_array<float> shadowMap,
    sampler shadowSampler)
{
    int cascade = sunShadowCascadeIndex(worldPosition, frame);
    if (cascade < 0) {
        return 1.0;
    }
    float4 clip = frame.shadowViewProjections[cascade] * float4(worldPosition, 1.0);
    float3 ndc = clip.xyz / clip.w;
    if (ndc.x < -1.0 || ndc.x > 1.0 || ndc.y < -1.0 || ndc.y > 1.0 || ndc.z < 0.0 || ndc.z > 1.0) {
        return 1.0;
    }
    float2 uv = ndc.xy * float2(0.5, -0.5) + 0.5;
    float compareDepth = ndc.z - shadowReceiverBias;
    int radius = int(frame.shadowSampleRadius);
    // Low quality: single hardware depth-compare tap, no PCF blur.
    if (radius <= 0) {
        return shadowMap.sample_compare(shadowSampler, uv, cascade, compareDepth);
    }
    float sum = 0.0;
    float taps = 0.0;
    for (int dy = -radius; dy <= radius; ++dy) {
        for (int dx = -radius; dx <= radius; ++dx) {
            float2 offset = float2(dx, dy) * frame.shadowInverseResolution;
            sum += shadowMap.sample_compare(shadowSampler, uv + offset, cascade, compareDepth);
            taps += 1.0;
        }
    }
    return sum / taps;
}

// The focus shadows: sharp maps around the actors nearest the camera
// (docs/skyrim/rendering/shadows.md). 1.0 where no focus map covers the point.
static inline float focusShadowFactor(
    float3 worldPosition,
    constant FrameUniforms &frame,
    depth2d_array<float> auxiliary,
    sampler shadowSampler)
{
    float lit = 1.0;
    uint count = min(frame.focusShadowCount, uint(ShadowConstantFocusCount));
    float texel = 1.0 / float(auxiliary.get_width());
    for (uint view = 0; view < count; ++view) {
        float4 clip = frame.focusShadowViewProjections[view] * float4(worldPosition, 1.0);
        float3 ndc = clip.xyz / clip.w;
        if (any(abs(ndc.xy) > 1.0) || ndc.z < 0.0 || ndc.z > 1.0) {
            continue;
        }
        float2 uv = (ndc.xy * float2(0.5, -0.5) + 0.5) * frame.focusShadowExtents[view];
        float compareDepth = ndc.z - frame.focusShadowBias;
        float sum = 0.0;
        for (int dy = -1; dy <= 1; ++dy) {
            for (int dx = -1; dx <= 1; ++dx) {
                float2 offset = float2(dx, dy) * texel;
                sum += auxiliary.sample_compare(shadowSampler, uv + offset, view, compareDepth);
            }
        }
        lit = min(lit, mix(1.0, sum / 9.0, frame.focusShadowStrengths[view]));
    }
    return lit;
}

// Sun-shadow attenuation for one world-space receiver: the darker of the cascades and
// the focus shadows. 1.0 (lit) when shadows are off.
static inline float sunShadowFactor(
    float3 worldPosition,
    constant FrameUniforms &frame,
    depth2d_array<float> shadowMap,
    depth2d_array<float> auxiliary,
    sampler shadowSampler)
{
    if (frame.shadowsEnabled == 0) {
        return 1.0;
    }
    return min(
        cascadeShadowFactor(worldPosition, frame, shadowMap, shadowSampler),
        focusShadowFactor(worldPosition, frame, auxiliary, shadowSampler));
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

// Render debug views. One function constant gates this block: shipping
// pipelines set it false so the branches fold away, and the debug pipelines
// set it true and pick a channel from FrameUniforms.debugMode. Every pipeline
// must define it, because Metal fails validation on an undefined referenced
// constant (Renderer.specializedFragment).

constant bool debugViewActive [[function_constant(FunctionConstantDebugView)]];

/// Everything the debug channels can read about one fragment. Grouped into a
/// struct so each geometry path passes one value rather than six arguments.
struct DebugSurface
{
    float3 worldPosition;
    float3 normal;
    float2 texcoord;
    /// Mip level the diffuse sampler would pick, or 0 for paths with no texture.
    float mipLevel;
    /// RenderLayerBit this draw belongs to.
    uint layerCategory;
};

/// One colour per sun-shadow cascade, grey past the last one (the region the
/// shading leaves unshadowed).
static inline float3 debugCascadeColor(int cascade)
{
    if (cascade == 0) {
        return float3(0.90, 0.25, 0.20);
    }
    if (cascade == 1) {
        return float3(0.30, 0.80, 0.35);
    }
    if (cascade == 2) {
        return float3(0.25, 0.50, 0.95);
    }
    return float3(0.35, 0.35, 0.35);
}

/// One colour per RenderLayerBit. Unknown values stay magenta, which reads as
/// "a draw reached the pass without a layer" rather than as a plausible layer.
static inline float3 debugLayerColor(uint layer)
{
    switch (layer) {
    case RenderLayerBitStatics:
        return float3(0.85, 0.85, 0.85);
    case RenderLayerBitActors:
        return float3(0.95, 0.55, 0.15);
    case RenderLayerBitDistantLOD:
        return float3(0.45, 0.40, 0.70);
    case RenderLayerBitTerrain:
        return float3(0.40, 0.70, 0.35);
    case RenderLayerBitWater:
        return float3(0.20, 0.55, 0.90);
    case RenderLayerBitSky:
        return float3(0.60, 0.80, 0.95);
    case RenderLayerBitGrass:
        return float3(0.65, 0.85, 0.30);
    case RenderLayerBitParticles:
        return float3(0.95, 0.85, 0.35);
    case RenderLayerBitTreeLOD:
        return float3(0.20, 0.55, 0.25);
    default:
        return float3(1.0, 0.0, 1.0);
    }
}

/// The debug channel's colour for one fragment. Opaque by design: a debug view
/// answers "what is here", so a cutout's own alpha must not fade the answer.
static inline float4 debugViewColor(constant FrameUniforms &frame, DebugSurface surface)
{
    switch (frame.debugMode) {
    case DebugViewModeWorldNormals:
        return float4(normalize(surface.normal) * 0.5 + 0.5, 1.0);
    case DebugViewModeTextureCoordinates:
        return float4(fract(surface.texcoord), 0.0, 1.0);
    case DebugViewModeMipLevel: {
        // Fine mips cool, coarse mips warm: a surface that jumps to red at
        // arm's length is sampling a mip far below the one it deserves.
        float ramp = saturate(surface.mipLevel / 8.0);
        return float4(mix(float3(0.15, 0.55, 0.95), float3(0.95, 0.30, 0.10), ramp), 1.0);
    }
    case DebugViewModeShadowCascade:
        return float4(debugCascadeColor(sunShadowCascadeIndex(surface.worldPosition, frame)), 1.0);
    case DebugViewModeLayerCategory:
        return float4(debugLayerColor(surface.layerCategory), 1.0);
    default:
        // Wireframe, and any mode a future channel adds before its shader half
        // lands: a flat bright line colour over the cleared attachment.
        return float4(0.85, 0.92, 1.0, 1.0);
    }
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
