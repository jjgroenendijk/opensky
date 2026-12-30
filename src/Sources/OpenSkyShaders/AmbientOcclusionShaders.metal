// The game's ambient occlusion: taps, contrast, an average inside each 2x2 block, a blend
// with last frame, and a blur
// (docs/skyrim/rendering/ambient-occlusion.md#the-games-occlusion-steps). It runs after the opaque
// surfaces, in view space: x right, y up, z the depth ahead.

#include "ShaderCommon.h"
#include "PostEffects.h"

constant float occlusionEnd = 7000.0;

static inline float occlusionViewDepth(float stored, constant OcclusionUniforms &occlusion)
{
    float below = stored + occlusion.viewDepth.x;
    return below < 0.0 ? occlusion.viewDepth.y / below : 1.0e9;
}

static inline float
occlusionDepthAt(int2 pixel, depth2d<float> depth, constant OcclusionUniforms &occlusion)
{
    int2 last = int2(depth.get_width(), depth.get_height()) - 1;
    return occlusionViewDepth(depth.read(uint2(clamp(pixel, int2(0), last))), occlusion);
}

// The view-space point of a pixel centre at a view depth.
static inline float3
occlusionPoint(float2 pixelCentre, float2 size, float z, constant OcclusionUniforms &occlusion)
{
    float2 ndc = pixelCentre / size * float2(2.0, -2.0) + float2(-1.0, 1.0);
    return float3((ndc - occlusion.projection.zw) / occlusion.projection.xy * z, z);
}

// The history target has 8 bits per channel, so the depth share takes two of them.
static inline float4 occlusionPacked(float value, float share)
{
    return float4(value, floor(share * 256.0) / 256.0, fract(share * 256.0), 0.0);
}

static inline float occlusionShare(float4 packed)
{
    return 0.9961089 * packed.g + 0.003891051 * packed.b;
}

// Level L (mip L - 1) keeps the view depth of pixel (q << L), one texel and no average.
kernel void occlusionDepthPyramid(
    uint2 gid [[thread_position_in_grid]],
    constant OcclusionUniforms &occlusion [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float, access::write> pyramid [[texture(PostComputeTextureIndexDepthPyramid)]])
{
    for (uint level = 1; level <= pyramid.get_num_mip_levels(); ++level) {
        uint2 cell = gid >> (level - 1);
        if (any((cell << (level - 1)) != gid) ||
            any(cell >= uint2(pyramid.get_width(level - 1), pyramid.get_height(level - 1)))) {
            return;
        }
        float z = occlusionDepthAt(int2(gid << 1), depth, occlusion);
        pyramid.write(float4(z), cell, level - 1);
    }
}

// A linear read by hand, because not every GPU filters a 32-bit float texture.
static inline float occlusionPyramidDepth(texture2d<float> pyramid, float2 uv, uint mip)
{
    int2 last = int2(pyramid.get_width(mip), pyramid.get_height(mip)) - 1;
    float2 place = uv * float2(last + 1) - 0.5;
    int2 corner = int2(floor(place));
    float2 share = place - float2(corner);
    float4 depths;
    for (int index = 0; index < 4; ++index) {
        int2 cell = clamp(corner + int2(index & 1, index >> 1), int2(0), last);
        depths[index] = pyramid.read(uint2(cell), mip).r;
    }
    return mix(mix(depths.x, depths.y, share.x), mix(depths.z, depths.w, share.x), share.y);
}

static inline float3 occlusionNormal(
    int2 pixel,
    float2 size,
    float3 point,
    depth2d<float> depth,
    constant OcclusionUniforms &occlusion)
{
    float3 steps[4];
    const int2 sides[4] = {int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1)};
    for (int side = 0; side < 4; ++side) {
        int2 beside = pixel + sides[side];
        steps[side] = occlusionPoint(
            float2(beside) + 0.5, size, occlusionDepthAt(beside, depth, occlusion), occlusion);
    }
    float3 normal = normalize(cross(
        postNeighbourStep(point, steps[0], steps[1]),
        postNeighbourStep(point, steps[2], steps[3])));
    return dot(normal, point) > 0.0 ? -normal : normal;
}

// The occlusion of each pixel after the contrast curve, 1 where nothing darkens it.
kernel void occlusionTrace(
    uint2 gid [[thread_position_in_grid]],
    constant OcclusionUniforms &occlusion [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> pyramid [[texture(PostComputeTextureIndexDepthPyramid)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float2 size = float2(output.get_width(), output.get_height());
    int2 pixel = int2(gid);
    float z = occlusionDepthAt(pixel, depth, occlusion);
    if (z >= occlusionEnd) {
        output.write(float4(1.0), gid);
        return;
    }
    float3 point = occlusionPoint(float2(gid) + 0.5, size, z, occlusion);
    float3 normal = occlusionNormal(pixel, size, point, depth, occlusion);
    float radius = occlusion.taps.x;
    float2 ndc = (float2(gid) + 0.5) / size * 2.0 - 1.0;
    float bias = occlusion.taps.z + 2.0 * dot(ndc, ndc) + 10.0 * max(z / occlusionEnd - 0.3, 0.0);
    float turn = postPixelTurn(gid);
    if (z <= 3500.0) {
        turn += postFrameTurn(occlusion.viewDepth.w);
    }
    float sum = 0.0;
    for (int tap = 0; tap < 5; ++tap) {
        float reach = 0.2 * (float(tap) + 0.5) * 100.0 * radius / z;
        float angle = (float(tap) + 0.5) * 2.512 + turn;
        float2 landed = float2(pixel + int2(trunc(float2(cos(angle), sin(angle)) * reach))) + 0.5;
        uint levels = pyramid.get_num_mip_levels();
        uint level = uint(clamp(int(floor(log2(max(reach, 1.0)))) - 3, 1, int(levels)));
        float tapDepth = occlusionPyramidDepth(pyramid, landed / size, level - 1);
        if (tapDepth < occlusion.viewDepth.z) {
            continue;
        }
        float3 toTap = occlusionPoint(landed, size, tapDepth, occlusion) - point;
        float squared = dot(toTap, toTap);
        float inside = max(radius * radius - squared, 0.0);
        sum += inside * inside * inside * max(dot(toTap, normal) - bias, 0.0) / (squared + 0.01);
    }
    output.write(float4(pow(max(1.0 - sum * occlusion.taps.y, 0.0), occlusion.taps.w)), gid);
}

// The two-step average of a 2x2 block: across, then down, where the depth changes by less
// than 0.02 units. Coarse derivatives: the top left pixel's differences serve the block.
static inline float occlusionBlockAverage(
    uint2 gid, texture2d<float> raw, depth2d<float> depth, constant OcclusionUniforms &occlusion)
{
    int2 origin = int2(gid & ~1u);
    int2 last = int2(raw.get_width(), raw.get_height()) - 1;
    int2 besides[3] = {origin, origin + int2(1, 0), origin + int2(0, 1)};
    float values[3];
    float depths[3];
    for (int index = 0; index < 3; ++index) {
        int2 pixel = min(besides[index], last);
        values[index] = raw.read(uint2(pixel)).r;
        depths[index] = occlusionDepthAt(pixel, depth, occlusion);
    }
    float2 side = float2(gid & 1u) - 0.5;
    float across = abs(depths[1] - depths[0]) < 0.02 ? values[1] - values[0] : 0.0;
    float down = abs(depths[2] - depths[0]) < 0.02 ? values[2] - values[0] : 0.0;
    return raw.read(gid).r - across * side.x - down * side.y;
}

// 1 where the pixel and the place 0.055 of the screen ahead along its motion move alike, down
// to 0.2. No motion has no direction; the game then compares with the top left corner.
static inline float occlusionMotionTerm(float2 motion, float2 uv, texture2d<float> motions)
{
    float speed = length(motion);
    float2 ahead = speed > 0.0 ? saturate(uv + 0.055 * motion / speed) : float2(0.0);
    float2 change = motion - motions.sample(postLinear, ahead).xy;
    return max(1.0 - 200.0 * length(change), 0.2);
}

// Averages the traced value and blends it with last frame's, at last frame's place.
kernel void occlusionBlend(
    uint2 gid [[thread_position_in_grid]],
    constant OcclusionUniforms &occlusion [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> raw [[texture(PostComputeTextureIndexSource)]],
    texture2d<float> motions [[texture(PostComputeTextureIndexMotion)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    float share = min(occlusionDepthAt(int2(gid), depth, occlusion) / occlusionEnd, 1.0);
    if (share >= 1.0) {
        output.write(occlusionPacked(1.0, 1.0), gid);
        return;
    }
    float current = occlusionBlockAverage(gid, raw, depth, occlusion);
    if (occlusion.history.z > 0.5) {
        float2 uv = (float2(gid) + 0.5) / float2(output.get_width(), output.get_height());
        float2 motion = motions.read(gid).xy;
        float4 previous = history.sample(postLinear, uv + motion);
        float sameValue = saturate(1.0 - occlusion.history.x * abs(current - previous.r));
        float sameDepth =
            max(1.0 - occlusion.history.y * abs(share - occlusionShare(previous)), 0.0);
        float weight = occlusionMotionTerm(motion, uv, motions) * sameValue * sameDepth;
        current = mix(current, previous.r, weight);
    }
    output.write(occlusionPacked(current, share), gid);
}

// 7 taps at 0, +-2, +-4, and +-6 pixels; a tap 3.5 units nearer or farther counts nothing.
static inline float
occlusionBlur(uint2 gid, int2 axis, texture2d<float> source, texture2d<float> blended)
{
    constexpr float weights[4] = {0.15317, 0.444893, 0.422649, 0.392902};
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float centre = occlusionShare(blended.read(gid));
    float sum = source.read(gid).r * weights[0];
    float total = weights[0];
    for (int step = 1; step < 4; ++step) {
        for (int side = -1; side <= 1; side += 2) {
            uint2 tap = uint2(clamp(int2(gid) + axis * (2 * step * side), int2(0), last));
            float gap = abs(occlusionShare(blended.read(tap)) - centre);
            float weight = weights[step] * max(1.0 - 2000.0 * gap, 0.0);
            sum += source.read(tap).r * weight;
            total += weight;
        }
    }
    return sum / (total + 0.0001);
}

kernel void occlusionBlurAcross(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> blended [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(occlusionBlur(gid, int2(1, 0), source, blended)), gid);
}

kernel void occlusionBlurDown(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> blended [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    output.write(float4(occlusionBlur(gid, int2(0, 1), source, blended)), gid);
}

// Occlusion darkens the lit colour before the fog is added, as in the game, so fog in front
// of a crease stays as bright as elsewhere.
static inline float3
occludeUnderFog(float3 color, float occlusion, float3 world, constant FrameUniforms &frame)
{
    float2 fog = fogAt(world, frame);
    // The surface scaled its fogged colour, so the fog's part carries the scale too.
    float3 fogPart = mix(frame.fogNearColor, frame.fogFarColor, fog.y) * fog.y * litOutputScale;
    return toLinear(fogPart + max(toGamma(color) - fogPart, 0.0) * occlusion);
}

// Darkens the scene drawn so far, in tile memory; the sky and snow stay as they are.
fragment float4 occlusionApplyFragment(
    SkyVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant OcclusionUniforms &occlusion [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(TextureIndexSceneDepth)]],
    texture2d<float> blurred [[texture(TextureIndexPostOcclusion)]],
    float4 scene [[color(0)]])
{
    uint2 pixel = uint2(in.position.xy);
    float stored = depth.read(pixel);
    if (stored >= 1.0 || scene.a < 0.5) {
        return scene;
    }
    float2 size = float2(depth.get_width(), depth.get_height());
    float3 point =
        occlusionPoint(in.position.xy, size, occlusionViewDepth(stored, occlusion), occlusion);
    float3 world =
        frame.cameraPosition + (occlusion.viewToWorld * float4(point.xy, -point.z, 0.0)).xyz;
    return float4(occludeUnderFog(scene.rgb, blurred.read(pixel).r, world, frame), scene.a);
}
