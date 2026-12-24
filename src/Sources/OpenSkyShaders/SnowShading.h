#ifndef SnowShading_h
#define SnowShading_h

#include "SceneAlpha.h"

// Snow under the improved snow option, as the game draws it on snow ground and on
// snow-material meshes (docs/skyrim/world/terrain.md#snow-ground).

// A white sheen at grazing angles, from the vertex and the mapped normal.
static inline float snowRim(float3 toEye, float3 vertexNormal, float3 normal)
{
    float geometry = pow(1.0 - saturate(dot(vertexNormal, toEye)), 3.0);
    float mapped = pow(1.0 - saturate(dot(normal, toEye)), 2.0);
    return geometry * mapped * 0.3;
}

// The grey that the game's composite adds to a snow pixel in the stored colour values, times
// the snow share: the luminance of the rim and the point lights' specular.
static inline float snowSheen(float rim, float3 pointSpecular)
{
    return dot(rim + pointSpecular, float3(0.3, 0.59, 0.11));
}

static inline float3 addSnowSheen(float3 lit, float sheen)
{
    return toLinear(toGamma(lit) + sheen);
}

// Until the subsurface pass, the alpha of a snow pixel holds the sheen beside the mask, as the
// bits of a negative half float: the mask in 120 steps above 3, then 8 bits of sheen. So the
// float is never subnormal or infinite. A sheen above 1.2 is white after the output scale.
constant float snowSheenRange = 1.2;
constant float snowMaskSteps = 120.0;

static inline float packSnow(float mask, float sheen)
{
    uint share = clamp(uint(round(mask * snowMaskSteps)), 1u, uint(snowMaskSteps)) + 3u;
    uint grey = uint(round(saturate(sheen / snowSheenRange) * 255.0));
    return float(as_type<half>(ushort(0x8000u | (share << 8) | grey)));
}

// The mask and the sheen of a packed alpha; no snow is (0, 0).
static inline float2 unpackSnow(float alpha)
{
    if (alpha >= 0.0) {
        return 0.0;
    }
    uint bits = uint(as_type<ushort>(half(alpha))) & 0x7FFFu;
    float mask = saturate((float(bits >> 8) - 3.0) / snowMaskSteps);
    return float2(mask, float(bits & 0xFFu) / 255.0 * snowSheenRange);
}

// The sparkle noise is the 2011 webgl-noise 3D simplex noise by Ian McEwan (Ashima Arts),
// MIT licence, as the game uses it (docs/opensky/decisions/webgl-noise.md). Copyright (C) 2011 by
// Ashima Arts. The licence text is in that page.
static inline float4 snowMod289(float4 x)
{
    return x - floor(x * (1.0 / 289.0)) * 289.0;
}

static inline float4 snowPermute(float4 x)
{
    return snowMod289(((x * 34.0) + 1.0) * x);
}

// The noise in about -1 to 1; most values lie near 0 (deviation about 0.37).
static inline float snowNoise(float3 v)
{
    const float2 c = float2(1.0 / 6.0, 1.0 / 3.0);
    const float4 d = float4(0.0, 0.5, 1.0, 2.0);
    float3 i = floor(v + dot(v, c.yyy));
    float3 x0 = v - i + dot(i, c.xxx);
    float3 g = step(x0.yzx, x0.xyz);
    float3 l = 1.0 - g;
    float3 i1 = min(g.xyz, l.zxy);
    float3 i2 = max(g.xyz, l.zxy);
    float3 x1 = x0 - i1 + c.xxx;
    float3 x2 = x0 - i2 + c.yyy;
    float3 x3 = x0 - d.yyy;
    i = i - floor(i * (1.0 / 289.0)) * 289.0;
    float4 p = snowPermute(
        snowPermute(
            snowPermute(i.z + float4(0.0, i1.z, i2.z, 1.0)) + i.y + float4(0.0, i1.y, i2.y, 1.0)) +
        i.x + float4(0.0, i1.x, i2.x, 1.0));
    // Gradients: 7 x 7 points over a square, mapped onto an octahedron.
    float3 ns = (1.0 / 7.0) * d.wyz - d.xzx;
    float4 j = p - 49.0 * floor(p * ns.z * ns.z);
    float4 xs = floor(j * ns.z);
    float4 ys = floor(j - 7.0 * xs);
    float4 x = xs * ns.x + ns.yyyy;
    float4 y = ys * ns.x + ns.yyyy;
    float4 h = 1.0 - abs(x) - abs(y);
    float4 b0 = float4(x.xy, y.xy);
    float4 b1 = float4(x.zw, y.zw);
    float4 s0 = floor(b0) * 2.0 + 1.0;
    float4 s1 = floor(b1) * 2.0 + 1.0;
    float4 sh = -step(h, float4(0.0));
    float4 a0 = b0.xzyw + s0.xzyw * sh.xxyy;
    float4 a1 = b1.xzyw + s1.xzyw * sh.zzww;
    float3 p0 = float3(a0.xy, h.x);
    float3 p1 = float3(a0.zw, h.y);
    float3 p2 = float3(a1.xy, h.z);
    float3 p3 = float3(a1.zw, h.w);
    float4 norm = 1.79284291400159 -
                  0.85373472095314 * float4(dot(p0, p0), dot(p1, p1), dot(p2, p2), dot(p3, p3));
    p0 *= norm.x;
    p1 *= norm.y;
    p2 *= norm.z;
    p3 *= norm.w;
    float4 m = max(0.6 - float4(dot(x0, x0), dot(x1, x1), dot(x2, x2), dot(x3, x3)), 0.0);
    m = m * m;
    return 42.0 * dot(m * m, float4(dot(p0, x0), dot(p1, x1), dot(p2, x2), dot(p3, x3)));
}

// The sparkle strength: noise squared, cut below 0.85, a quarter in full shadow, gone by
// 1000 units. The composite adds it after the fog.
static inline float snowSparkle(float3 world, float shadow, float3 camera)
{
    float value = saturate((snowNoise(world * 6.0 * 0.07) + 1.0) * 0.5);
    float sparkle = value * value;
    if (sparkle < 0.85) {
        return 0.0;
    }
    sparkle *= shadow + (1.0 - shadow) * 0.25;
    return sparkle * (1.0 - smoothstep(0.0, 1000.0, distance(world, camera)));
}

#endif /* SnowShading_h */
