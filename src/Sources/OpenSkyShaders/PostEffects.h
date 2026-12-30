// Screen-space effects of the image-space composite (docs/skyrim/rendering/post-effects.md).
// Each one reads the scene colour copy and the scene depth copy of the split pass.

#ifndef PostEffects_h
#define PostEffects_h

#include "SceneAlpha.h"
#include "SnowShading.h"

constexpr sampler postNearest(filter::nearest, address::clamp_to_edge);
constexpr sampler postLinear(filter::linear, address::clamp_to_edge);

// A pixel's world position, rebuilt from its stored depth.
static inline float3 postWorldPosition(float2 uv, float depth, constant PostEffectUniforms &post)
{
    float4 clip = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, depth, 1.0);
    float4 world = post.inverseViewProjection * clip;
    return world.xyz / world.w;
}

static inline float3 postWorldAt(float2 uv, depth2d<float> depth, constant PostEffectUniforms &post)
{
    return postWorldPosition(uv, depth.sample(postNearest, uv), post);
}

// The game's per-pixel turn of the taps: an integer hash of the pixel, read as radians.
static inline float postPixelTurn(uint2 pixel)
{
    uint hash = (3u * pixel.x) ^ ((pixel.x + 1u) * pixel.y);
    return fmod(float(hash) * 10.0, 6.2831853);
}

// A new turn from 0 to pi each frame, from the frame counter.
static inline float postFrameTurn(float frame)
{
    uint state = uint(frame) * 747796405u + 2891336453u;
    state = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    state = (state >> 22u) ^ state;
    return float(state) * (3.14159265 / 4294967296.0);
}

// The shorter of the two steps to the neighbours, so an edge does not bend the normal.
static inline float3 postNeighbourStep(float3 world, float3 ahead, float3 behind)
{
    float3 forward = ahead - world;
    float3 back = world - behind;
    return dot(forward, forward) < dot(back, back) ? forward : back;
}

// Perceptual brightness: the square root of linear luminance.
static inline float postLuma(float3 color)
{
    return sqrt(max(dot(color, float3(0.2126, 0.7152, 0.0722)), 0.0));
}

// FXAA (fast approximate anti-aliasing): where the four diagonal neighbours differ in
// brightness, find the edge direction from them and average along it.
static inline float3 postFXAA(texture2d<float> scene, float2 uv, float2 texel)
{
    float3 middle = scene.sample(postLinear, uv).rgb;
    float northWest = postLuma(scene.sample(postLinear, uv + float2(-1, -1) * texel).rgb);
    float northEast = postLuma(scene.sample(postLinear, uv + float2(1, -1) * texel).rgb);
    float southWest = postLuma(scene.sample(postLinear, uv + float2(-1, 1) * texel).rgb);
    float southEast = postLuma(scene.sample(postLinear, uv + float2(1, 1) * texel).rgb);
    float centre = postLuma(middle);
    float lowest = min(centre, min(min(northWest, northEast), min(southWest, southEast)));
    float highest = max(centre, max(max(northWest, northEast), max(southWest, southEast)));
    if (highest - lowest < max(0.0312, highest * 0.125)) {
        return middle;
    }
    float2 direction = float2(
        (southWest + southEast) - (northWest + northEast),
        (northWest + southWest) - (northEast + southEast));
    float reduce = max((northWest + northEast + southWest + southEast) * 0.03125, 1.0 / 128.0);
    float scale = 1.0 / (min(abs(direction.x), abs(direction.y)) + reduce);
    direction = clamp(direction * scale, -8.0, 8.0) * texel;
    float3 near = 0.5 * (scene.sample(postLinear, uv - direction / 6.0).rgb +
                         scene.sample(postLinear, uv + direction / 6.0).rgb);
    float3 wide = near * 0.5 + 0.25 * (scene.sample(postLinear, uv - direction * 0.5).rgb +
                                       scene.sample(postLinear, uv + direction * 0.5).rgb);
    float wideLuma = postLuma(wide);
    return (wideLuma < lowest || wideLuma > highest) ? near : wide;
}

typedef struct
{
    float2 uv;
    float2 texel;
    float2 pixel;
    float depth;
    float3 world;
} PostPixel;

// The surface normal from the depth of the four neighbours, turned to face the camera.
static inline float3 postSurfaceNormal(
    PostPixel pixel, float3 camera, depth2d<float> depth, constant PostEffectUniforms &post)
{
    float3 normal = normalize(cross(
        postNeighbourStep(
            pixel.world, postWorldAt(pixel.uv + float2(pixel.texel.x, 0), depth, post),
            postWorldAt(pixel.uv - float2(pixel.texel.x, 0), depth, post)),
        postNeighbourStep(
            pixel.world, postWorldAt(pixel.uv + float2(0, pixel.texel.y), depth, post),
            postWorldAt(pixel.uv - float2(0, pixel.texel.y), depth, post))));
    return dot(normal, camera - pixel.world) < 0.0 ? -normal : normal;
}

// One cascade tap per march step; the march takes many steps, so each takes one tap.
static inline float postSunLit(
    float3 world, constant FrameUniforms &frame, depth2d_array<float> shadowMap, sampler compare)
{
    int cascade = sunShadowCascadeIndex(world, frame);
    if (cascade < 0) {
        return 1.0;
    }
    // The beams have a bias of their own (docs/skyrim/rendering/shadows.md#the-sunbeams).
    float bias = cascade == 0 ? 0.01 : 0.0;
    return cascadeShadowFactor(world, cascade, bias, 0.0, frame, shadowMap, compare);
}

// Value noise from 0 to 1 over a lattice of unit cells, smooth between the corners. The
// lattice repeats every 32 cells, as the game's noise volume does.
static inline float postHash(float3 cell)
{
    cell -= 32.0 * floor(cell / 32.0);
    return fract(sin(dot(cell, float3(127.1, 311.7, 74.7))) * 43758.5453);
}

static inline float postValueNoise(float3 position)
{
    float3 cell = floor(position);
    float3 t = position - cell;
    t = t * t * (3.0 - 2.0 * t);
    float bottom =
        mix(mix(postHash(cell), postHash(cell + float3(1, 0, 0)), t.x),
            mix(postHash(cell + float3(0, 1, 0)), postHash(cell + float3(1, 1, 0)), t.x), t.y);
    float top =
        mix(mix(postHash(cell + float3(0, 0, 1)), postHash(cell + float3(1, 0, 1)), t.x),
            mix(postHash(cell + float3(0, 1, 1)), postHash(cell + float3(1, 1, 1)), t.x), t.y);
    return mix(bottom, top, t.z);
}

// VOLI density: 1 where the noise is full, thinner by up to the density share elsewhere.
// The noise fades to a quarter over 150 units above the camera.
static inline float postAirDensity(float3 world, float3 camera, constant PostEffectUniforms &post)
{
    float share = post.volumetricDensity.x;
    if (share <= 0.0) {
        return 1.0;
    }
    float3 moved = world - post.volumetricDrift.xyz;
    float noise = postValueNoise(moved / max(post.volumetricDensity.y, 0.01));
    float fade = 1.0 - 0.75 * smoothstep(0.0, 1.0, saturate((world.z - camera.z) / 150.0));
    return 1.0 + share * (noise * fade - 1.0);
}

static inline float3 postViewForward(constant PostEffectUniforms &post)
{
    return normalize(postWorldPosition(float2(0.5), 0.5, post) - post.camera.xyz);
}

// How much of the sun light the air sends to the eye, by the cosine between the two.
static inline float postLightPhase(float cosine, constant PostEffectUniforms &post)
{
    float asymmetry = post.volumetricLight.w;
    float forward =
        (1.0 - asymmetry * asymmetry) / (12.566371 * max(1.0 - asymmetry * cosine, 1.0e-3));
    return 1.0 + post.volumetricPhase.x * (forward - 1.0);
}

// The blurred light times its colour, added to the game's colour values with no clamp to 1.
static inline float3 postVolumetricLight(
    float3 color,
    float2 uv,
    constant FrameUniforms &frame,
    constant PostEffectUniforms &post,
    texture2d<float> applied)
{
    float3 light = frame.sunColor * post.volumetricColour.w + post.volumetricColour.rgb;
    float amount = applied.sample(postLinear, uv).r;
    return toLinear(max(toGamma(max(color, 0.0)) + light * amount, 0.0));
}

// Where the depth of field is sharp, how far past it the blur grows, and how strong it is.
struct PostFocus
{
    float clear;
    float span;
    float strength;
    uint sides;
};

// The game's view-centre focus: the depth at the view centre, mixed with a ring around it
// by the centre weight; the sky and far taps count as 50,000 units.
static inline float
postCentreFocus(float3 camera, depth2d<float> depth, constant PostEffectUniforms &post)
{
    float centreWeight = post.depthOfFieldMode.w * 8.0;
    float sum = 0.0;
    float weights = 0.0;
    for (int tap = 0; tap < 9; ++tap) {
        float angle = float(tap) * 0.7853982;
        float2 uv = tap == 8 ? float2(0.5) : 0.5 + float2(cos(angle), sin(angle)) * 0.05;
        float stored = depth.sample(postNearest, uv);
        float range = stored >= 1.0
                          ? 50000.0
                          : min(distance(postWorldPosition(uv, stored, post), camera), 50000.0);
        float weight = tap == 8 ? centreWeight : 1.0;
        sum += range * weight;
        weights += weight;
    }
    return sum / weights;
}

// The frame's values, or with code bit 7 the game's ramps: past a 100-unit focus the
// range grows from 100 to 10,000 and the strength falls from 0.8 to 0.56 by 1,000 units.
static inline PostFocus
postFocusPlane(float3 camera, depth2d<float> depth, constant PostEffectUniforms &post)
{
    uint sides = uint(post.depthOfFieldMode.y);
    if (post.depthOfFieldMode.z < 0.5) {
        // The range is the width of the ramp past the focus distance.
        return {
            post.depthOfField.y, max(post.depthOfField.z, 1.0), max(post.depthOfField.x, 0.0),
            sides};
    }
    float focus = postCentreFocus(camera, depth, post);
    float share = saturate((focus - 100.0) / 900.0);
    return {focus, mix(100.0, 10000.0, share), mix(0.8, 0.56, share), sides};
}

// How much one view depth blurs, 0 to 1: a ramp from the focus distance over the range, by
// the code's low bits: both sides (0), the near side (1), the far side (2), or none (3).
static inline float postFocusBlur(float z, PostFocus focus)
{
    float nearBlur = saturate((focus.clear - z) / focus.span);
    float farBlur = saturate((z - focus.clear) / focus.span);
    switch (focus.sides) {
    case 0:
        return max(nearBlur, farBlur);
    case 1:
        return nearBlur;
    case 2:
        return farBlur;
    default:
        return 0.0;
    }
}

static inline float postFocusDepth(float3 world, constant FrameUniforms &frame)
{
    return max(dot(world - frame.cameraPosition, frame.cameraForward), 0.0);
}

// A sky pixel with the sky flag reads 9 depths 3 pixels apart: all sky stays sharp, else
// the average depth of the rest blurs, halved by the share of sky.
static inline float postSkyFocusBlur(
    PostPixel pixel,
    PostFocus focus,
    depth2d<float> depth,
    constant FrameUniforms &frame,
    constant PostEffectUniforms &post)
{
    float2 step = 3.0 / float2(depth.get_width(), depth.get_height());
    float sum = 0.0;
    float solid = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            float2 uv = pixel.uv + float2(x, y) * step;
            float stored = depth.sample(postNearest, uv);
            if (stored < 1.0) {
                sum += postFocusDepth(postWorldPosition(uv, stored, post), frame);
                solid += 1.0;
            }
        }
    }
    if (solid == 0.0) {
        return 0.0;
    }
    float skyShare = 1.0 - solid / 9.0;
    return postFocusBlur(sum / solid, focus) * (1.0 - 0.5 * skyShare);
}

// Depth of field, as the game mixes it: the sharp colour and the blurred quarter-size copy,
// by the pixel's blur amount. The copy is of the scene before the other effects, which add
// to the colour after this step.
static inline float3 postDepthOfField(
    float3 color,
    PostPixel pixel,
    bool sky,
    constant FrameUniforms &frame,
    texture2d<float> blurred,
    depth2d<float> depth,
    constant PostEffectUniforms &post)
{
    PostFocus focus = postFocusPlane(frame.cameraPosition, depth, post);
    float blur;
    if (!sky) {
        blur = postFocusBlur(postFocusDepth(pixel.world, frame), focus);
    } else if (post.depthOfFieldMode.x > 0.5) {
        blur = postFocusBlur(1.0e9, focus);
    } else {
        blur = postSkyFocusBlur(pixel, focus, depth, frame, post);
    }
    float amount = focus.strength * blur;
    if (amount <= 0.0) {
        return color;
    }
    return mix(color, blurred.sample(postLinear, pixel.uv).rgb, amount);
}

// Every effect the frame turned on, in order, over the colour of one pixel.
// What the post-effect compute passes wrote for the composite.
struct PostTracedMaps
{
    texture2d<float> indirect;
    texture2d<float> flare;
    texture2d<float> volumetric;
    texture2d<float> focusBlur;
    texture2d<float> reflection;
    depth2d_array<float> sunShadow;
    depth2d_array<float> focusShadow;
};

// The snow sparkles, added to the fogged scene in the game's stored colour values, times the
// snow share and the weather's sunlight (docs/skyrim/world/terrain.md#snow-ground).
static inline float3 postSnowSparkle(
    float3 color,
    PostPixel pixel,
    constant FrameUniforms &frame,
    texture2d<float> scene,
    PostTracedMaps traced,
    sampler compare)
{
    // Any share above exactly 0 sparkles; the subsurface and occlusion tests use 0.00001.
    float share = postSnowMask(scene.sample(postNearest, pixel.uv).a);
    if (share <= 0.0) {
        return color;
    }
    float shadow =
        sunShadowFactor(pixel.world, 0, frame, traced.sunShadow, traced.focusShadow, compare);
    float sparkle = snowSparkle(pixel.world, shadow, frame.cameraPosition) * share;
    if (sparkle <= 0.0) {
        return color;
    }
    // The grass light holds the sunlight colour with no image space scale.
    return toLinear(saturate(toGamma(max(color, 0.0)) + sparkle * frame.grassLight.rgb));
}

static inline float3 postApply(
    float3 color,
    PostPixel pixel,
    constant FrameUniforms &frame,
    constant PostEffectUniforms &post,
    texture2d<float> scene,
    depth2d<float> depth,
    PostTracedMaps traced,
    sampler compare)
{
    bool sky = pixel.depth >= 1.0;
    if ((post.effects & PostEffectFlagDepthOfField) != 0) {
        color = postDepthOfField(color, pixel, sky, frame, traced.focusBlur, depth, post);
    }
    if ((post.effects & PostEffectFlagIndirectLight) != 0 && !sky) {
        color += traced.indirect.sample(postLinear, pixel.uv).rgb;
    }
    if ((post.effects & PostEffectFlagReflection) != 0 && !sky &&
        postReflectionMask(scene.sample(postNearest, pixel.uv).a) > 0.00001) {
        // The game's intensity 0.8 twice, and at most 0.4 of the pixel's own light.
        float3 reflected = traced.reflection.sample(postLinear, pixel.uv).rgb;
        color += min(max(reflected * 0.64, 0.0), 0.4 * color);
    }
    if ((post.effects & PostEffectFlagSnowSparkles) != 0 && !sky) {
        color = postSnowSparkle(color, pixel, frame, scene, traced, compare);
    }
    if ((post.effects & PostEffectFlagVolumetricLight) != 0) {
        color = postVolumetricLight(color, pixel.uv, frame, post, traced.volumetric);
    }
    if ((post.effects & PostEffectFlagImageFlare) != 0) {
        // The flare is in the game's stored colour values, which are gamma values here.
        color = toLinear(toGamma(max(color, 0.0)) + traced.flare.sample(postLinear, pixel.uv).rgb);
    }
    return color;
}

#endif /* PostEffects_h */
