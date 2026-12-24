#include "ShaderCommon.h"

// Exterior sky: fullscreen triangle. With weather active the sky uses the
// CPU-blended WTHR palette in FrameUniforms; otherwise the procedural
// time-of-day palette below.

vertex SkyVertexOut skyVertex(uint vertexID [[vertex_id]])
{
    float2 positions[3] = {float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0)};
    SkyVertexOut out;
    out.position = float4(positions[vertexID], 1.0, 1.0);
    out.uv = positions[vertexID] * 0.5 + 0.5;
    return out;
}

// The pixel's view ray, rebuilt from the camera basis, so it holds at any aspect ratio.
static float3 skyViewRay(SkyVertexOut in, constant FrameUniforms &frame)
{
    float4 rightClip =
        frame.viewProjectionMatrix * float4(frame.cameraForward + frame.cameraRight, 0.0);
    float4 upClip = frame.viewProjectionMatrix * float4(frame.cameraForward + frame.cameraUp, 0.0);
    float2 ndc = in.uv * 2.0 - 1.0;
    float tanX = abs(rightClip.x) > 1e-5 ? rightClip.w / rightClip.x : 1.0;
    float tanY = abs(upClip.y) > 1e-5 ? upClip.w / upClip.y : 1.0;
    return normalize(
        frame.cameraForward + frame.cameraRight * (ndc.x * tanX) + frame.cameraUp * (ndc.y * tanY));
}

// 0 at and below the horizon, 1 from 35 degrees up: the span a level view used to show
// from the bottom to the top of the screen. So the horizon colour meets the far fog.
static float skyHeight(float3 ray)
{
    return saturate(asin(clamp(ray.z, -1.0, 1.0)) / 0.6108652);
}

// The sun sits along the same direction that lights the scene, so the disc stays round.
// Returns (disc, glow), both zero once the sun is below the horizon.
static float2 skySunDiscAndGlow(float3 ray, constant FrameUniforms &frame)
{
    float3 towardSun = -normalize(frame.sunDirection);
    float aboveHorizon = smoothstep(-0.05, 0.05, towardSun.z);
    float angle = acos(clamp(dot(ray, towardSun), -1.0, 1.0));
    float disc = (1.0 - smoothstep(0.016, 0.02, angle)) * aboveHorizon;
    float glow = exp(-angle * 12.0) * aboveHorizon;
    return float2(disc, glow);
}

// The opacity of the lowest rings of the game's dome, out of 255, by elevation in degrees. Every
// ring above them is opaque.
constant float skyLowRingElevations[4] = {0.0, 0.47, 1.48, 2.09};
constant float skyLowRingAlphas[4] = {0.0, 56.0, 205.0, 255.0};

static float skyElevation(float3 ray)
{
    return asin(clamp(ray.z, -1.0, 1.0)) * 57.29578;
}

// 0 at and below the horizon, where the game draws no sky.
static float skyDomeAlpha(float elevation)
{
    float alpha = elevation <= 0.0 ? 0.0 : 255.0;
    for (int ring = 0; ring < 3; ++ring) {
        if (elevation > skyLowRingElevations[ring] && elevation <= skyLowRingElevations[ring + 1]) {
            float along = (elevation - skyLowRingElevations[ring]) /
                          (skyLowRingElevations[ring + 1] - skyLowRingElevations[ring]);
            alpha = mix(skyLowRingAlphas[ring], skyLowRingAlphas[ring + 1], along);
        }
    }
    return alpha / 255.0;
}

// The weights of the horizon, sky-lower, and sky-upper colours on the rings of the game's
// dome, out of 255, by elevation in degrees (docs/skyrim/sky/celestial-sky.md).
constant float skyRingElevations[13] = {0.0,   2.09,  3.58,  5.63, 9.67,  14.51, 18.0,
                                        19.39, 26.84, 34.92, 47.0, 59.06, 73.9};
constant float3 skyRingWeights[14] = {float3(255, 0, 0),   float3(255, 0, 0),   float3(238, 18, 0),
                                      float3(205, 56, 0),  float3(125, 146, 0), float3(40, 232, 0),
                                      float3(5, 255, 4),   float3(2, 255, 5),   float3(0, 196, 78),
                                      float3(0, 120, 149), float3(0, 47, 212),  float3(0, 16, 240),
                                      float3(0, 3, 251),   float3(0, 0, 255)};

static float3 skyRingWeight(float elevation)
{
    float lower = 0.0;
    for (int ring = 0; ring < 13; ++ring) {
        float upper = ring < 12 ? skyRingElevations[ring + 1] : 90.0;
        if (elevation <= upper) {
            float along = saturate((elevation - lower) / max(upper - lower, 1e-3));
            return mix(skyRingWeights[ring], skyRingWeights[ring + 1], along) / 255.0;
        }
        lower = upper;
    }
    return float3(0, 0, 1);
}

// Weather sky: the game's dome weights of the horizon, sky-lower, and sky-upper colours,
// over the black the game clears to, with the sun disc and glow tinted by the weather sun and
// sun-glare colours, unless the textured sun draws them (weatherSkyEnabled 2).
static float4 weatherSky(float3 ray, constant FrameUniforms &frame)
{
    float elevation = skyElevation(ray);
    float3 weight = skyRingWeight(max(elevation, 0.0));
    float3 color = weight.x * frame.weatherHorizonColor + weight.y * frame.weatherSkyLowerColor +
                   weight.z * frame.weatherSkyUpperColor;
    color *= skyDomeAlpha(elevation);
    if (frame.weatherSkyEnabled == 2) {
        return float4(toLinear(color), 1.0);
    }

    float2 sun = skySunDiscAndGlow(ray, frame);
    float3 tint =
        frame.weatherSunColor /
        max(max3(frame.weatherSunColor.r, frame.weatherSunColor.g, frame.weatherSunColor.b), 1e-3);
    color += frame.weatherGlareColor * sun.y * 0.5;
    color = mix(color, mix(tint, float3(1.0), 0.6), sun.x);
    return float4(toLinear(color), 1.0);
}

fragment float4 skyFragment(
    SkyVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]])
{
    float hour = fmod(frame.timeOfDayHours + 24.0, 24.0);
    float3 ray = skyViewRay(in, frame);
    if (frame.weatherSkyEnabled != 0) {
        return weatherSky(ray, frame);
    }
    float sunrise = smoothstep(5.0, 8.0, hour);
    float sunset = 1.0 - smoothstep(18.0, 21.0, hour);
    float daylight = sunrise * sunset;
    float dawnDistance = min(abs(hour - 6.0), abs(hour - 19.0));
    float twilight = exp(-0.5 * pow(dawnDistance / 1.2, 2.0));

    float3 nightUpper = float3(0.008, 0.015, 0.045);
    float3 dayUpper = float3(0.10, 0.34, 0.72);
    float3 nightHorizon = float3(0.025, 0.035, 0.075);
    float3 dayHorizon = float3(0.58, 0.74, 0.88);
    float3 warmHorizon = float3(0.95, 0.33, 0.12);
    float3 upper = mix(nightUpper, dayUpper, daylight);
    float3 horizon = mix(nightHorizon, dayHorizon, daylight);
    horizon = mix(horizon, warmHorizon, saturate(twilight * 0.7));
    float3 color = mix(horizon, upper, smoothstep(0.05, 0.92, skyHeight(ray)));

    float2 sun = skySunDiscAndGlow(ray, frame);
    color += float3(1.0, 0.72, 0.36) * sun.y * 0.22;
    color = mix(color, float3(1.0, 0.95, 0.82), sun.x);
    return float4(color, 1.0);
}

// Weather cloud layers on the dome shapes of meshes\sky\clouds.nif. The dome
// follows the camera and draws behind everything, after the sky gradient.

typedef struct
{
    float4 position [[position]];
    float4 color;
    float2 texcoord;
} CloudVertexOut;

vertex CloudVertexOut cloudVertex(
    uint vertexID [[vertex_id]],
    const device CloudVertex *vertices [[buffer(BufferIndexVertices)]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant CloudLayerUniforms &layer [[buffer(BufferIndexDrawUniforms)]])
{
    CloudVertex source = vertices[vertexID];
    float4 clip =
        frame.viewProjectionMatrix * float4(frame.cameraPosition + source.position.xyz, 1.0);
    // Any depth inside the clip range: the dome draws with no depth test.
    clip.z = clip.w * 0.5;
    CloudVertexOut out;
    out.position = clip;
    out.color = source.color;
    out.texcoord = source.texcoord + layer.uvOffset;
    return out;
}

fragment float4 cloudFragment(
    CloudVertexOut in [[stage_in]],
    constant CloudLayerUniforms &layer [[buffer(BufferIndexDrawUniforms)]],
    texture2d<float> cloudMap [[texture(TextureIndexDiffuse)]],
    texture2d<float> fadeMap [[texture(TextureIndexCloudFade)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]])
{
    float4 texel = cloudMap.sample(trilinear, in.texcoord);
    if (layer.fadeShare > 0.0) {
        texel = mix(texel, fadeMap.sample(trilinear, in.texcoord), layer.fadeShare);
    }
    // The dome's vertex colours are (1, 0, 0, a): only the alpha, an edge fade, is used.
    float alpha = texel.a * layer.colorAlpha.a * in.color.a;
    // The colour carries the scene scale; the game adds the sky scale lift to it.
    return float4(toLinear(toGamma(texel.rgb) * layer.colorAlpha.rgb + layer.lift), alpha);
}
