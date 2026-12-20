// The thin-feature hold after the temporal scaler. The jitter moves a thin, high-contrast
// detail on and off a pixel, and MetalFX lets part of that through each frame. The game's
// TAA holds such a pixel's history toward 0.99 while it stays still; this pass does the
// same on the scaler's output (docs/opensky/rendering/temporal-aa.md#how-opensky-does-it).

#include "ShaderCommon.h"

// The game's luma, (R + 2G + B) / 4, on gamma values.
static inline float holdLuma(float3 linear)
{
    float3 gamma = pow(saturate(linear), 1.0 / 2.2);
    return (gamma.r + 2.0 * gamma.g + gamma.b) * 0.25;
}

kernel void thinFeatureHold(
    texture2d<float> scaled [[texture(ThinHoldTextureIndexScaled)]],
    texture2d<float> history [[texture(ThinHoldTextureIndexHistory)]],
    texture2d<float> motion [[texture(ThinHoldTextureIndexMotion)]],
    texture2d<uint> stencil [[texture(ThinHoldTextureIndexStencil)]],
    texture2d<float> reactive [[texture(ThinHoldTextureIndexReactive)]],
    texture2d<float, access::write> held [[texture(ThinHoldTextureIndexOutput)]],
    constant UpscaleMotionUniforms &uniforms [[buffer(BufferIndexMotionUniforms)]],
    uint2 pixel [[thread_position_in_grid]])
{
    uint2 size = uint2(scaled.get_width(), scaled.get_height());
    if (any(pixel >= size)) {
        return;
    }
    float3 centre = scaled.read(pixel).rgb;
    float centreLuma = holdLuma(centre);
    float3 low = centre;
    float3 high = centre;
    int alike = 0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            if (x == 0 && y == 0) {
                continue;
            }
            int2 at = clamp(int2(pixel) + int2(x, y), int2(0), int2(size) - 1);
            float3 neighbour = scaled.read(uint2(at)).rgb;
            low = min(low, neighbour);
            high = max(high, neighbour);
            alike += abs(holdLuma(neighbour) - centreLuma) < 0.2 ? 1 : 0;
        }
    }
    float thin = alike < 4 ? 1.0 : 0.0;

    float2 uv = (float2(pixel) + 0.5) / float2(size);
    uint2 inputSize = uint2(motion.get_width(), motion.get_height());
    uint2 source = min(uint2(uv * float2(inputSize)), inputSize - 1);
    float2 moved = motion.read(source).xy;
    // MetalFX already blends the history of a moving pixel, and a second blend left a trail.
    // So only a pixel that moves less than an eighth of an output pixel keeps any history.
    float still = max(0.0, 1.0 - length(moved * float2(size)) / 0.125);
    if (uniforms.surfacesAnimate > 0.5 && (stencil.read(source).r & StencilBitHeldOut) != 0) {
        still = 0.0;
    }
    still *= 1.0 - reactive.read(source).r;

    constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);
    float4 past = uniforms.resetsHistory > 0.5 ? float4(centre, 0.0)
                                               : history.sample(linearClamp, uv + moved);
    float count = saturate(0.95 * past.a + 0.25 * thin);
    // The game lets a thin pixel's history leave the 3x3 range above a count of 0.9025. Here
    // that kept a moving pole's colour on the ground it left, so the history always stays in.
    float3 pastColour = clamp(past.rgb, low, high);
    // The game's weight at rest: 0.8 of the history, toward 0.99 for a thin detail.
    // Jitter moves a pixel's gamma colour by about 0.03. A larger step in any channel is a real
    // change, such as the ground a moving object left or a moving shadow, so the history gives
    // way to it.
    float3 step = abs(pow(saturate(pastColour), 1.0 / 2.2) - pow(saturate(centre), 1.0 / 2.2));
    float change = smoothstep(0.02, 0.08, max(step.r, max(step.g, step.b)));
    float hold = mix(0.8, 0.99, count) * still * (1.0 - change);
    held.write(float4(mix(centre, pastColour, hold), count * still), pixel);
}
