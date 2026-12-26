#pragma once

// Lit-mesh surface terms past the diffuse. The model follows NifSkope's open GLSL
// shaders (sk_default, sk_msn, sk_multilayer): docs/skyrim/rendering/surface-shading.md.

#include "ShaderCommon.h"

static inline float3x3 upper3x3(float4x4 matrix)
{
    return float3x3(matrix[0].xyz, matrix[1].xyz, matrix[2].xyz);
}

static inline void setBasis(thread StaticVertexOut &out, float3x3 basis)
{
    out.basisX = basis[0];
    out.basisY = basis[1];
    out.basisZ = basis[2];
}

static inline bool hasTerm(uint terms, ShadingTerm term)
{
    return (terms & uint(term)) != 0;
}

static inline float3 unitOrZero(float3 vector)
{
    return vector * rsqrt(max(length_squared(vector), 1e-12));
}

// Tangent along +u and bitangent along +v, of length 1 and square to the normal. The screen
// derivatives give them, so the vertex layout needs none. The sign of the UV area cancels the
// direction of the screen axes, a mirrored UV, and a back face. Both are 0 without a UV gradient.
static inline float3x3 textureFrame(float3 normal, float3 position, float2 uv)
{
    float3 dp1 = dfdx(position);
    float3 dp2 = dfdy(position);
    float2 duv1 = dfdx(uv);
    float2 duv2 = dfdy(uv);
    float side = sign(duv1.x * duv2.y - duv2.x * duv1.y);
    float3 tangent = unitOrZero(dp1 * duv2.y - dp2 * duv1.y) * side;
    float3 bitangent = unitOrZero(dp2 * duv1.x - dp1 * duv2.x) * side;
    return float3x3(
        unitOrZero(tangent - normal * dot(tangent, normal)),
        unitOrZero(bitangent - normal * dot(bitangent, normal)), normal);
}

// The value a file stores, from a texel the sampler decoded as sRGB.
static inline float3 storedValue(float3 linear)
{
    float3 high = 1.055 * pow(max(linear, 0.0), 1.0 / 2.4) - 0.055;
    return select(high, 12.92 * linear, linear <= 0.0031308);
}

// The linear value the sampler would give for a stored value.
static inline float3 sampledValue(float3 stored)
{
    float3 high = pow((max(stored, 0.0) + 0.055) / 1.055, 2.4);
    return select(high, stored / 12.92, stored <= 0.04045);
}

// The game's tint of a face and of skin, on stored values. A tint of 0.5 changes nothing
// (docs/skyrim/rendering/surface-shading.md#faces-skin-and-hair).
static inline float3 softBlend(float3 base, float3 tint)
{
    return base * base + 2.0 * base * tint * (1.0 - base);
}

// What one light adds. Each sum is later scaled by its own texture or colour.
struct LightSums
{
    float3 diffuse;
    float3 specular;
    float3 back;
    float3 rim;
    float3 soft;
};

struct LightGeometry
{
    float3 normal;
    float3 toEye;
    /// The two normals of the anisotropic highlight, and what tints the second one's lobe:
    /// the hair colour, or 0 on a shape that is not hair.
    float3 softened;
    float3 shifted;
    float3 lobeTint;
    float gloss;
    float softWrap;
    float rimPower;
};

// docs/skyrim/rendering/surface-shading.md#anisotropic-highlight
static inline float highlightLobe(float3 normal, float3 toLight, float3 halfway, float gloss)
{
    return pow(1.0 - min(abs(dot(normal, toLight) - dot(normal, halfway)), 1.0), gloss);
}

static inline float3 anisotropicHighlight(LightGeometry geometry, float3 toLight, float3 halfway)
{
    float soft = highlightLobe(geometry.softened, toLight, halfway, geometry.gloss);
    float shifted = highlightLobe(geometry.shifted, toLight, halfway, geometry.gloss);
    return (shifted * geometry.lobeTint + 0.7 * soft) * max(toLight.z, 0.0);
}

static void
addLight(thread LightSums &sums, LightGeometry geometry, float3 toLight, float3 colour, uint terms)
{
    float3 n = geometry.normal;
    float facing = dot(n, toLight);
    float lambert = max(facing, 0.0);
    sums.diffuse += colour * lambert;
    if (hasTerm(terms, ShadingTermSpecular)) {
        float3 halfway = normalize(toLight + geometry.toEye);
        if (hasTerm(terms, ShadingTermAnisotropicLighting)) {
            sums.specular += colour * anisotropicHighlight(geometry, toLight, halfway);
        } else {
            float highlight = pow(max(dot(n, halfway), 0.0), geometry.gloss);
            sums.specular += colour * highlight * step(0.0, facing);
        }
    }
    if (hasTerm(terms, ShadingTermBackLighting)) {
        sums.back += colour * max(-facing, 0.0);
    }
    if (hasTerm(terms, ShadingTermRimLighting)) {
        float edge = pow(1.0 - saturate(dot(n, geometry.toEye)), geometry.rimPower);
        sums.rim += colour * edge * saturate(dot(-toLight, geometry.toEye));
    }
    if (hasTerm(terms, ShadingTermSoftLighting)) {
        // The game's soft light: the wrapped curve less the plain one
        // (docs/skyrim/rendering/surface-shading.md#the-games-lit-surface).
        float wrap = saturate((facing + geometry.softWrap) / (1.0 + geometry.softWrap));
        float plain = saturate(facing);
        float soft = wrap * wrap * (3.0 - 2.0 * wrap) - plain * plain * (3.0 - 2.0 * plain);
        sums.soft += colour * max(soft, 0.0);
    }
}

static inline void addPointLights(
    thread LightSums &sums,
    LightGeometry geometry,
    float3 worldPosition,
    const device PointLightUniform *lights,
    uint count,
    uint terms,
    PointShadows shadows)
{
    for (uint index = 0; index < count; ++index) {
        float3 toLight = lights[index].positionRadius.xyz - worldPosition;
        float distanceToLight = length(toLight);
        if (isPastRadius(lights[index], distanceToLight)) {
            continue;
        }
        float radius = max(lights[index].positionRadius.w, 0.0001);
        float reach = saturate(distanceToLight / radius);
        float attenuation = 1.0 - reach * reach;
        float3 direction = toLight / max(distanceToLight, 0.0001);
        float3 colour =
            lights[index].colorFalloff.rgb * attenuation * pointShadowAt(shadows, index);
        addLight(sums, geometry, direction, colour, terms);
    }
}

// Skyrim cube maps are DirectX cubes: Y up and left-handed. The world is Z up and
// right-handed, so swapping Y and Z converts both at once.
static inline float3 cubeDirection(float3 world)
{
    return float3(world.x, world.z, world.y);
}

// sk_multilayer's inner-layer lookup: the view ray bends at the surface and
// reaches the inner layer `thickness` texels down. The game assumes a 1024 map.
static inline float2 innerLayerCoordinate(
    float2 uv, float3 toEyeTangent, float3 normalTangent, constant DrawUniforms &draw, float alpha)
{
    // The game leaves the mixed normal shorter than 1.
    float3 mixedNormal = mix(float3(0, 0, 1), normalTangent, saturate(draw.multiLayer.y));
    float3 reflected = reflect(-toEyeTangent, mixedNormal);
    float3 transmitted = float3(reflected.xy, -reflected.z);
    float depth = draw.multiLayer.x * alpha / max(abs(transmitted.z), 0.0001);
    float2 texel = 1.0 / (1024.0 * max(draw.multiLayer.zw, 0.0001));
    return (uv + texel * depth * transmitted.xy) * draw.multiLayer.zw;
}

// The sparkles of a shape with projected UVs and the multi-index snow flag. The noise
// map's blue channel, at three scales of the mesh UV, raised to y, summed, times z, and
// times a fixed-view highlight to the power w, flashes fully at 0.5 or more.
struct SparkleInput
{
    float2 uv;
    float3 normal;
    float4 params;
    float mask;
};

static inline float3 sparkleLight(
    SparkleInput input,
    float3 lightColour,
    float3 toLight,
    texture2d<float> noise,
    sampler trilinear)
{
    constexpr float3 view = float3(0.57735027);
    float size = abs(input.params.x);
    float sum = 0.0;
    constexpr float powers[3] = {1.3, 1.6, 1.9};
    for (uint scale = 0; scale < 3; ++scale) {
        float value = min(noise.sample(trilinear, input.uv * pow(size, powers[scale])).b, 1.0);
        sum += pow(value, input.params.y);
    }
    float highlight = saturate(dot(reflect(view, input.normal), -toLight));
    float glint = sum * input.params.z * pow(highlight, input.params.w) >= 0.5 ? 1.0 : 0.0;
    float facing = saturate(dot(input.normal, normalize(toLight + view)));
    return lightColour * glint * facing * input.mask;
}

// The game's character light: a grey fill on every actor, not shadowed. The primary lobe
// faces the camera; the secondary lights faces that look down, as light bounced off the ground.
static inline float3 characterLight(float3 normal, float3 toEye, constant FrameUniforms &frame)
{
    float primary = saturate(dot(normal, toEye));
    float secondary = saturate(dot(normal, float3(0.0, 0.164399, -0.986394)));
    float4 light = frame.characterLight;
    return float3((light.x * primary + light.y * secondary) * light.z);
}

// Screen-door fade: the game's 4x4 ordered dither, indexed by x then y, turns alpha into a
// share of whole pixels. A pixel shows while alpha is at least its threshold.
static inline float screenDoorThreshold(float2 pixel)
{
    const float pattern[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
    uint2 cell = uint2(pixel) % 4;
    return clamp(pattern[cell.x * 4 + cell.y] / 15.0, 1.0 / 255.0, 254.0 / 255.0);
}
