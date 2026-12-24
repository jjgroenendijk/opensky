#include "ShaderCommon.h"
#include "SurfaceShading.h"

// The look of an invisible actor: its shapes write how far to move the picture behind them into
// the bend image, and a fullscreen pass moves it
// (docs/skyrim/camera/actor-camera-fade.md#refraction).

/// Red and green: the direction, 0.5 for none. Blue: the strength. Alpha: 1 on the actor.
/// `dimmed` carries the strength, with the distance fade in it.
fragment float4 actorBendFragment(
    StaticVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    texture2d<float> normalMap [[texture(TextureIndexSurfaceNormal)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]])
{
    float2 ripple = 0.0;
    if (hasTerm(draw.materialFlags, ShadingTermNormalMap)) {
        float2 texel = normalMap.sample(trilinear, in.texcoord).rg;
        ripple = 0.9 * clamp(2.0 * (texel - 0.5), -0.1, 0.1);
    }
    // A shape with a model-space map has no vertex normal here: the game turns (1, 1, 1).
    bool modelSpace = hasTerm(draw.materialFlags, ShadingTermModelSpaceNormals);
    float3 normal = modelSpace ? in.basisX + in.basisY + in.basisZ : normalize(in.normal);
    float2 facing = float2(dot(normal, frame.cameraRight), dot(normal, frame.cameraUp));
    float depth = dot(in.worldPosition - frame.cameraPosition, frame.cameraForward);
    float spread = max(1.0, 0.8 + depth / 750.0);
    float2 bend = 0.5 + 0.5 * (ripple + clamp(facing, -0.1, 0.1)) / spread;
    return float4(bend, in.dimmed * in.color.a, 1.0);
}

/// Above 0.85 and below 0.15 a coordinate moves slower toward the edge of the screen.
static float2 nearEdge(float2 at)
{
    float2 high = 0.85 + 0.78 * (at - 0.85);
    float2 low = 0.15 - 0.78 * (0.15 - at);
    return select(select(at, low, at < 0.15), high, at > 0.85);
}

fragment float4 actorBentPictureFragment(
    SkyVertexOut in [[stage_in]],
    texture2d<float> scene [[texture(TextureIndexSceneColor)]],
    texture2d<float> bendImage [[texture(TextureIndexActorBend)]])
{
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    uint2 pixel = uint2(in.position.xy);
    float4 bend = bendImage.read(pixel);
    float4 straight = scene.read(pixel);
    float2 shift = 0.1 * bend.b * (bend.rg - 0.5);
    float2 at = in.position.xy / float2(scene.get_width(), scene.get_height());
    at += float2(-shift.x, shift.y);
    at = mix(at, nearEdge(at), bend.b);
    if (bendImage.sample(nearest, at).a == 0.0) {
        return straight;
    }
    return float4(scene.sample(smooth, at).rgb, straight.a);
}
