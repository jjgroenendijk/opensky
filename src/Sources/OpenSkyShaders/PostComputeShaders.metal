// The compute passes that run between the scene copy and the image-space composite: the
// surface normals and the indirect light (docs/skyrim/rendering/post-effects.md#indirect-light).

#include "ShaderCommon.h"
#include "PostEffects.h"

// The world normal of each pixel from its depth, once a frame, for the indirect
// light and the reflection traces; the sky writes 0. The same pass writes the depth pyramid the
// indirect light taps read: level L (mip L - 1) holds the depth of pixel (q << L), a
// point sample, so a far tap reads a small texture.
kernel void postSurface(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]],
    texture2d<float, access::write> pyramid [[texture(PostComputeTextureIndexDepthPyramid)]])
{
    uint2 size = uint2(output.get_width(), output.get_height());
    if (any(gid >= size)) {
        return;
    }
    float stored = depth.read(gid);
    for (uint level = 1; level <= pyramid.get_num_mip_levels(); ++level) {
        uint2 cell = gid >> level;
        if (any((cell << level) != gid) ||
            any(cell >= uint2(pyramid.get_width(level - 1), pyramid.get_height(level - 1)))) {
            break;
        }
        pyramid.write(float4(stored), cell, level - 1);
    }
    float2 texel = 1.0 / float2(size);
    float2 uv = (float2(gid) + 0.5) * texel;
    if (stored >= 1.0) {
        output.write(float4(0.0), gid);
        return;
    }
    PostPixel pixel = {uv, texel, float2(gid) + 0.5, stored, postWorldPosition(uv, stored, post)};
    output.write(float4(postSurfaceNormal(pixel, post.camera.xyz, depth, post), 0.0), gid);
}

// The game's indirect light tap: how much the two surfaces face each other, less a bias,
// over |v|^4, times (R^2 - |v|^2)^3 and a linear falloff to the radius. The tap normal is
// turned around: the game's comes out as noise, and a clean one would reject every facing tap.
static inline float
indirectTapWeight(float3 toTap, float3 normal, float3 tapNormal, float bias, float radius)
{
    float squared = dot(toTap, toTap);
    float facing = dot(toTap, normal) * dot(-toTap, tapNormal);
    float inside = max(radius * radius - squared, 0.0);
    float falloff = 1.0 - saturate(sqrt(squared) / radius);
    return max((facing - bias) / (squared * squared + 0.01), 0.0) * inside * inside * inside *
           falloff;
}

// Last frame's indirect light, at last frame's place of the pixel. The weight: 0.3 times how
// alike the depth is, times the sum over the channels of how alike each is; 0 near the
// screen edge.
static inline float3 indirectBlend(
    float3 current,
    float2 uv,
    float depthShare,
    texture2d<float> history,
    constant PostEffectUniforms &post)
{
    if (post.indirectLight.w < 0.5) {
        return current;
    }
    if (any(uv < 0.01) || any(uv > 0.99)) {
        return current;
    }
    float4 previous = history.sample(postLinear, uv);
    float sameDepth = max(1.0 - 200.0 * abs(depthShare - previous.a), 0.0);
    float3 alike = max(1.0 - 0.7 * abs(previous.rgb - current), 0.0);
    float weight = 0.3 * sameDepth * (alike.r + alike.g + alike.b);
    return mix(current, previous.rgb, weight);
}

// One bounce of colour from nearby surfaces: 15 taps on a spiral `100 R / z` pixels wide,
// blended with last frame, then faded out by 10,000 units. Writes the light and the view
// depth over 7,000, capped at 1, which the history compares.
kernel void indirectLightTrace(
    uint2 gid [[thread_position_in_grid]],
    constant PostEffectUniforms &post [[buffer(BufferIndexPostEffectUniforms)]],
    depth2d<float> depth [[texture(PostComputeTextureIndexDepth)]],
    texture2d<float> scene [[texture(PostComputeTextureIndexScene)]],
    texture2d<float> history [[texture(PostComputeTextureIndexHistory)]],
    texture2d<float> normals [[texture(PostComputeTextureIndexNormal)]],
    texture2d<float> pyramid [[texture(PostComputeTextureIndexDepthPyramid)]],
    texture2d<float> motions [[texture(PostComputeTextureIndexMotion)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    uint2 size = uint2(output.get_width(), output.get_height());
    if (any(gid >= size)) {
        return;
    }
    float2 texel = 1.0 / float2(size);
    float2 uv = (float2(gid) + 0.5) * texel;
    float stored = depth.sample(postNearest, uv);
    if (stored >= 1.0) {
        output.write(float4(0.0, 0.0, 0.0, 1.0), gid);
        return;
    }
    PostPixel pixel = {uv, texel, float2(gid) + 0.5, stored, postWorldPosition(uv, stored, post)};
    float3 camera = post.camera.xyz;
    float3 forward = normalize(postWorldPosition(float2(0.5), 0.5, post) - camera);
    float viewDepth = max(dot(pixel.world - camera, forward), 1.0);
    float depthShare = min(viewDepth / 7000.0, 1.0);
    // The game keeps the history's depth in 8 bits.
    float storedShare = round(depthShare * 255.0) / 255.0;
    // The fade is 0 from 10000 units on, so such a pixel traces nothing.
    if (viewDepth >= 10000.0) {
        output.write(float4(0.0, 0.0, 0.0, storedShare), gid);
        return;
    }
    float3 normal = normals.read(gid).xyz;
    float radius = post.indirectLight.x;
    float2 ndc = uv * 2.0 - 1.0;
    float bias = post.indirectLight.z + 5.0 * dot(ndc, ndc) + 10.0 * max(depthShare - 0.3, 0.0);
    float spread = 100.0 * radius / viewDepth;
    float turn = postPixelTurn(gid);
    if (viewDepth <= 3500.0) {
        turn += postFrameTurn(post.camera.w);
    }
    // The taps turn by a fixed 3.349334 radians each, so one sine and cosine serve them all.
    float2 direction = float2(cos(turn + 1.674667), sin(turn + 1.674667));
    const float2x2 step = float2x2(float2(-0.978499, -0.206250), float2(0.206250, -0.978499));
    int2 last = int2(size) - 1;
    uint levels = pyramid.get_num_mip_levels();
    float3 sum = 0.0;
    for (int tap = 0; tap < 15; ++tap, direction = step * direction) {
        float2 offset = direction * spread * ((float(tap) + 0.5) / 15.0);
        // The game rebuilds a tap from the pixel it lands in, read at the pyramid level of
        // its distance: clamp(floor(log2 h) - 3, 0, 4).
        int2 landed = int2(gid) + int2(trunc(offset));
        if (any(landed < 0) || any(landed > last)) {
            continue;
        }
        uint level = uint(clamp(int(floor(log2(max(length(offset), 1.0)))) - 3, 0, int(levels)));
        uint2 cell = uint2(landed) >> level;
        float tapStored;
        if (level == 0) {
            tapStored = depth.read(cell);
        } else {
            uint2 cells = uint2(pyramid.get_width(level - 1), pyramid.get_height(level - 1));
            cell = min(cell, cells - 1);
            tapStored = pyramid.read(cell, level - 1).r;
        }
        if (tapStored >= 1.0) {
            continue;
        }
        uint2 tapPixel = cell << level;
        float2 tapUV = (float2(tapPixel) + 0.5) * texel;
        float3 tapWorld = postWorldPosition(tapUV, tapStored, post);
        // The weight is 0 past the radius, and where |v . N| |v| cannot pass the bias
        // whatever the tap normal is. Such a tap needs no normal and no colour.
        float3 toTap = tapWorld - pixel.world;
        float squared = dot(toTap, toTap);
        if (squared >= radius * radius || abs(dot(toTap, normal)) * sqrt(squared) <= bias) {
            continue;
        }
        float3 tapNormal = normals.read(tapPixel).xyz;
        float weight = indirectTapWeight(toTap, normal, tapNormal, bias, radius);
        sum += weight * scene.read(tapPixel).rgb;
    }
    float radiusCubed = radius * radius * radius;
    float3 light = max(sum / (radiusCubed * radiusCubed) * post.indirectLight.y / 3.0, 0.0);
    light = indirectBlend(light, uv + motions.read(gid).xy, depthShare, history, post);
    light *= smoothstep(0.0, 1.0, saturate((10000.0 - viewDepth) / 10000.0));
    output.write(float4(light, storedShare), gid);
}

// The engine's plain separable blur: 15 taps one pixel apart, with no depth test. The
// weights are a Gaussian of deviation 7 / 3, which the game's table is not known to be.
static inline float4 indirectBlur(uint2 gid, int2 axis, texture2d<float> source)
{
    constexpr float weights[8] = {0.1712, 0.1562, 0.1186, 0.0749, 0.0394, 0.0172, 0.0063, 0.0019};
    int2 last = int2(source.get_width(), source.get_height()) - 1;
    float4 sum = source.read(gid) * weights[0];
    for (int step = 1; step < 8; ++step) {
        for (int side = -1; side <= 1; side += 2) {
            uint2 tap = uint2(clamp(int2(gid) + axis * (step * side), int2(0), last));
            sum += source.read(tap) * weights[step];
        }
    }
    return sum;
}

kernel void indirectBlurHorizontal(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    output.write(indirectBlur(gid, int2(1, 0), source), gid);
}

kernel void indirectBlurVertical(
    uint2 gid [[thread_position_in_grid]],
    texture2d<float> source [[texture(PostComputeTextureIndexSource)]],
    texture2d<float, access::write> output [[texture(PostComputeTextureIndexOutput)]])
{
    if (any(gid >= uint2(output.get_width(), output.get_height()))) {
        return;
    }
    output.write(indirectBlur(gid, int2(0, 1), source), gid);
}
