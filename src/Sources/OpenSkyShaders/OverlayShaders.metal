#include "ShaderCommon.h"

// Depth-tested world-space debug overlay. Triangles and line segments share
// one vertex/color pipeline; CPU submission groups the two topologies into
// adjacent ranges of the same per-frame upload.

typedef struct
{
    float4 position [[position]];
    float4 color;
} OverlayVertexOut;

vertex OverlayVertexOut overlayVertex(
    uint vertexID [[vertex_id]],
    const device OverlayVertex *vertices [[buffer(BufferIndexOverlayVertices)]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]])
{
    const device OverlayVertex &in = vertices[vertexID];
    OverlayVertexOut out;
    out.position = frame.viewProjectionMatrix * float4(in.position, 1.0);
    out.color = in.color;
    return out;
}

fragment float4 overlayFragment(OverlayVertexOut in [[stage_in]])
{
    float alpha = saturate(in.color.a);
    return float4(in.color.rgb * alpha, alpha);
}

// Screen-space 2D UI overlay, drawn last with depth off. Vertices are
// framebuffer pixels (top-left origin, y down), read by vertex_id. One pipeline
// draws fills and text: fills sample the atlas white texel, glyphs their
// coverage cell. Output is premultiplied for the premultiplied-over blend.

typedef struct
{
    float4 position [[position]];
    float2 uv;
    float4 color;
} UIVertexOut;

vertex UIVertexOut uiVertex(
    uint vertexID [[vertex_id]],
    const device UIVertex *vertices [[buffer(BufferIndexUIVertices)]],
    constant UIFrameUniforms &frame [[buffer(BufferIndexUIUniforms)]])
{
    const device UIVertex &in = vertices[vertexID];
    float2 normalized = in.position / frame.viewportSize;
    UIVertexOut out;
    // Pixel origin top-left, y down -> NDC origin center, y up. z = 0 keeps UI
    // in front; the pass runs depth-test-always with writes off.
    out.position = float4(normalized.x * 2.0 - 1.0, 1.0 - normalized.y * 2.0, 0.0, 1.0);
    out.uv = in.uv;
    out.color = in.color;
    return out;
}

fragment float4 uiFragment(
    UIVertexOut in [[stage_in]],
    texture2d<float> atlas [[texture(TextureIndexUIAtlas)]],
    sampler uiSampler [[sampler(SamplerIndexUIAtlas)]])
{
    float coverage = atlas.sample(uiSampler, in.uv).r;
    float alpha = in.color.a * coverage;
    return float4(in.color.rgb * alpha, alpha);
}

// SWF display-list layer, drawn after the 3D scene and before the dev UI.
// Each draw carries its own transform in SWFDrawUniforms. Fills resolve in
// straight alpha, apply the CXFORM, then premultiply for blending. Clip layers
// use the stencil-only swfMaskFragment.

typedef struct
{
    float4 position [[position]];
    float2 uv;
    float2 fillPosition;
} SWFVertexOut;

static inline float2 swfApplyAffine(float4 rotation, float2 translation, float2 p)
{
    return float2(
        rotation.x * p.x + rotation.z * p.y + translation.x,
        rotation.y * p.x + rotation.w * p.y + translation.y);
}

// One axis of DefineScalingGrid, as SWFSceneScalingGrid.remap does it.
static inline float
swfScaleGridAxis(float value, float low, float high, float gridLow, float gridHigh, float scale)
{
    float lead = gridLow - low;
    float trail = high - gridHigh;
    if (scale <= 0.0 || gridHigh <= gridLow || lead < 0.0 || trail < 0.0 ||
        scale * (high - low) <= lead + trail) {
        return value;
    }
    if (value < gridLow) {
        return low + (value - low) / scale;
    }
    if (value > gridHigh) {
        return high - (high - value) / scale;
    }
    float centreLow = low + lead / scale;
    float centreHigh = high - trail / scale;
    return centreLow + (value - gridLow) * (centreHigh - centreLow) / (gridHigh - gridLow);
}

vertex SWFVertexOut swfVertex(
    uint vertexID [[vertex_id]],
    const device SWFVertex *vertices [[buffer(BufferIndexSWFVertices)]],
    constant SWFDrawUniforms &draw [[buffer(BufferIndexSWFUniforms)]])
{
    const device SWFVertex &in = vertices[vertexID];
    float2 position = in.position;
    if (draw.scaleGridScale.x > 0.0) {
        position = float2(
            swfScaleGridAxis(
                position.x, draw.scaleGridBounds.x, draw.scaleGridBounds.z, draw.scaleGrid.x,
                draw.scaleGrid.z, draw.scaleGridScale.x),
            swfScaleGridAxis(
                position.y, draw.scaleGridBounds.y, draw.scaleGridBounds.w, draw.scaleGrid.y,
                draw.scaleGrid.w, draw.scaleGridScale.y));
    }
    float2 clip = swfApplyAffine(draw.transformRotation, draw.transformTranslation, position);
    SWFVertexOut out;
    out.position = float4(clip, 0.0, 1.0);
    out.uv = in.uv;
    out.fillPosition = swfApplyAffine(draw.fillRotation, draw.fillTranslation, in.position);
    return out;
}

/// A focal radial gradient's parameter: the distance from the focal point F = (f, 0) to p,
/// over the distance from F to the unit circle along the same ray (spec p. 136).
static inline float swfFocalParameter(float2 p, float focal)
{
    float2 f = float2(clamp(focal, -0.999, 0.999), 0.0);
    float2 offset = p - f;
    float distance = length(offset);
    if (distance < 1e-6) {
        return 0.0;
    }
    float2 direction = offset / distance;
    float along = dot(f, direction);
    float reach = -along + sqrt(along * along - dot(f, f) + 1.0);
    return distance / reach;
}

/// SpreadMode folding of the raw gradient parameter into 0..1 (spec p. 135).
static inline float swfSpread(float t, uint mode)
{
    if (mode == SWFGradientSpreadRepeat) {
        return fract(t);
    }
    if (mode == SWFGradientSpreadReflect) {
        float period = fract(t * 0.5) * 2.0;
        return period <= 1.0 ? period : 2.0 - period;
    }
    return saturate(t);
}

/// The draw's colour before blending: straight alpha, in gamma values, as Flash
/// and every colour a movie holds use them.
static float4 swfStraightColor(
    SWFVertexOut in,
    constant SWFDrawUniforms &draw,
    texture2d<float> glyphAtlas,
    texture2d<float> bitmap,
    texture2d<float> gradientRamp,
    sampler clampSampler,
    sampler repeatSampler)
{
    float4 straight = draw.baseColor;
    switch (draw.fillMode) {
    case SWFFillModeGlyph:
        straight.a *= glyphAtlas.sample(clampSampler, in.uv).r;
        break;
    case SWFFillModeBitmap: {
        float4 sampled = draw.bitmapTiled != 0 ? bitmap.sample(repeatSampler, in.fillPosition)
                                               : bitmap.sample(clampSampler, in.fillPosition);
        if (draw.sourcePremultiplied != 0 && sampled.a > 0.0) {
            sampled.rgb /= sampled.a;
        }
        straight = sampled;
        break;
    }
    case SWFFillModeLinearGradient:
    case SWFFillModeRadialGradient:
    case SWFFillModeFocalRadialGradient: {
        // Gradient square: fillPosition is normalized to -1..1; the linear
        // parameter runs left -> right, the radial one out from the center
        // (spec chapter 7, pp. 134-136).
        float raw = draw.fillMode == SWFFillModeLinearGradient ? in.fillPosition.x * 0.5 + 0.5
                    : draw.fillMode == SWFFillModeRadialGradient
                        ? length(in.fillPosition)
                        : swfFocalParameter(in.fillPosition, draw.gradientFocal);
        float t = swfSpread(raw, draw.gradientSpread);
        straight = gradientRamp.sample(clampSampler, float2(t, draw.gradientV));
        break;
    }
    default:
        break;
    }
    return saturate(straight * draw.colorMultiply + draw.colorAdd);
}

/// Mixes a straight colour into the target by blend mode, in gamma values
/// (docs/skyrim/formats/swf-display-list.md#blend-modes). The target holds linear values. A mode
/// that only takes light away adds no coverage.
static float4 swfBlend(float4 source, float4 target, uint mode)
{
    if (source.a <= 0.0) {
        return target;
    }
    float3 below = toGamma(saturate(target.rgb));
    float3 faded = mix(float3(1.0), source.rgb, source.a);
    float3 mixed = source.rgb * source.a + below * (1.0 - source.a);
    float alpha = source.a + target.a * (1.0 - source.a);
    switch (mode) {
    case 1:
        mixed = below * faded;
        alpha = target.a;
        break;
    case 2:
        mixed = max(source.rgb, below);
        break;
    case 3:
        mixed = min(faded, below);
        alpha = target.a;
        break;
    case 4:
        mixed = below + source.rgb * source.a;
        break;
    case 5:
        mixed = below - source.rgb * source.a;
        alpha = target.a;
        break;
    default:
        break;
    }
    return float4(toLinear(saturate(mixed)), saturate(alpha));
}

// Flash blends gamma values. The shader reads the target, which holds linear
// values, blends in gamma, and writes linear, so the pipeline blend is off.
fragment float4 swfFragment(
    SWFVertexOut in [[stage_in]],
    float4 target [[color(0)]],
    constant SWFDrawUniforms &draw [[buffer(BufferIndexSWFUniforms)]],
    texture2d<float> glyphAtlas [[texture(TextureIndexUIAtlas)]],
    texture2d<float> bitmap [[texture(TextureIndexSWFBitmap)]],
    texture2d<float> gradientRamp [[texture(TextureIndexSWFGradient)]],
    sampler clampSampler [[sampler(SamplerIndexUIAtlas)]],
    sampler repeatSampler [[sampler(SamplerIndexSWFRepeat)]])
{
    float4 source =
        swfStraightColor(in, draw, glyphAtlas, bitmap, gradientRamp, clampSampler, repeatSampler);
    return swfBlend(source, target, draw.blendMode);
}

typedef struct
{
    float4 position [[position]];
    /// Pixels in the layer textures.
    float2 place;
} SWFLayerVertexOut;

vertex SWFLayerVertexOut swfLayerVertex(
    uint vertexID [[vertex_id]],
    constant SWFLayerUniforms &layer [[buffer(BufferIndexSWFUniforms)]])
{
    const float2 corners[6] = {{0, 0}, {1, 0}, {0, 1}, {0, 1}, {1, 0}, {1, 1}};
    float2 corner = corners[vertexID];
    SWFLayerVertexOut out;
    out.position = float4(mix(layer.clipRect.xy, layer.clipRect.zw, corner), 0.0, 1.0);
    out.place = mix(layer.layerRect.xy, layer.layerRect.zw, corner);
    return out;
}

/// One pixel of a layer: premultiplied, in gamma values. Outside its box there is nothing.
static float4 swfLayerTexel(
    texture2d<float> picture, sampler linear, float2 place, constant SWFLayerUniforms &layer)
{
    if (any(place < layer.layerRect.xy) || any(place > layer.layerRect.zw)) {
        return float4(0.0);
    }
    float2 size = float2(picture.get_width(), picture.get_height());
    float2 inside = clamp(place, layer.layerRect.xy + 0.5, layer.layerRect.zw - 0.5);
    float4 texel = picture.sample(linear, inside / size, level(0));
    return float4(toGamma(texel.rgb), texel.a);
}

/// Half of a box blur: the weighted samples along one axis.
static float4 swfLayerBlurred(
    texture2d<float> picture,
    sampler linear,
    float2 place,
    float2 axis,
    const device float4 *weights,
    constant SWFLayerUniforms &layer)
{
    float4 sum = float4(0.0);
    for (uint index = 0; index < layer.kernelCount; ++index) {
        float weight = weights[layer.kernelStart + index / 4][index % 4];
        float2 step = axis * float(index) * layer.kernelStep;
        sum += weight * swfLayerTexel(picture, linear, place + step, layer);
        if (index > 0) {
            sum += weight * swfLayerTexel(picture, linear, place - step, layer);
        }
    }
    return sum;
}

/// The first half of a layer's blur, from its picture into the blur texture.
fragment float4 swfLayerBlurFragment(
    SWFLayerVertexOut in [[stage_in]],
    constant SWFLayerUniforms &layer [[buffer(BufferIndexSWFUniforms)]],
    const device float4 *weights [[buffer(BufferIndexSWFVertices)]],
    texture2d<float> picture [[texture(TextureIndexSWFBitmap)]],
    sampler linear [[sampler(SamplerIndexUIAtlas)]])
{
    float4 sum = swfLayerBlurred(picture, linear, in.place, float2(1.0, 0.0), weights, layer);
    return float4(toLinear(saturate(sum.rgb)), saturate(sum.a));
}

/// A filter's colour where `cover` of it shows. A strong text shadow stops at full cover.
static inline float4 swfFilterColor(float4 color, float cover)
{
    float4 drawn = color * cover;
    return drawn / max(1.0, drawn.a);
}

/// A shadow or a glow. `reach` is the blurred alpha at the shadow's place.
static inline float4 swfShadowed(float4 object, float reach, constant SWFLayerUniforms &layer)
{
    bool knockout = (layer.flags & SWFLayerFlagKnockout) != 0;
    if ((layer.flags & SWFLayerFlagHidesObject) != 0) {
        return swfFilterColor(layer.color, reach * layer.strength);
    }
    if ((layer.flags & SWFLayerFlagInner) != 0) {
        float4 drawn = swfFilterColor(layer.color, (1.0 - reach) * layer.strength);
        return object.a * (knockout ? drawn : object * reach + drawn);
    }
    float4 drawn = object + swfFilterColor(layer.color, reach * layer.strength) * (1.0 - object.a);
    return knockout ? drawn * (1.0 - object.a) : drawn;
}

/// A bevel. `lit` and `dark` are the blurred alpha one offset behind and one ahead.
static inline float4
swfBevelled(float4 object, float lit, float dark, constant SWFLayerUniforms &layer)
{
    if ((layer.flags & SWFLayerFlagHidesObject) != 0) {
        return layer.highlight * lit;
    }
    if ((layer.flags & SWFLayerFlagInner) != 0) {
        float light = saturate((1.0 - lit) - 0.5 * (1.0 - dark));
        float shade = saturate((1.0 - dark) - 0.5 * (1.0 - lit));
        return object.a *
               (object * (1.0 - light - shade) + layer.highlight * light + layer.color * shade);
    }
    float4 drawn = object + (layer.highlight * lit + layer.color * dark) * (1.0 - object.a);
    return (layer.flags & SWFLayerFlagKnockout) != 0 ? drawn * (1.0 - object.a) : drawn;
}

/// Filters a finished layer and mixes it into the picture around it. The rules are on
/// docs/skyrim/formats/swf-display-list.md#how-a-filter-draws.
fragment float4 swfLayerFragment(
    SWFLayerVertexOut in [[stage_in]],
    float4 target [[color(0)]],
    constant SWFLayerUniforms &layer [[buffer(BufferIndexSWFUniforms)]],
    const device float4 *weights [[buffer(BufferIndexSWFVertices)]],
    texture2d<float> picture [[texture(TextureIndexSWFBitmap)]],
    texture2d<float> blurred [[texture(TextureIndexSWFGradient)]],
    sampler linear [[sampler(SamplerIndexUIAtlas)]])
{
    const float2 down = float2(0.0, 1.0);
    float4 object = swfLayerTexel(picture, linear, in.place, layer);
    float4 drawn = object;
    switch (layer.kind) {
    case SWFLayerKindShadow: {
        float reach =
            swfLayerBlurred(blurred, linear, in.place - layer.offset, down, weights, layer).a;
        drawn = swfShadowed(object, reach, layer);
        break;
    }
    case SWFLayerKindBlur:
        drawn = swfLayerBlurred(blurred, linear, in.place, down, weights, layer);
        break;
    case SWFLayerKindBevel: {
        float lit =
            swfLayerBlurred(blurred, linear, in.place - layer.offset, down, weights, layer).a;
        float dark =
            swfLayerBlurred(blurred, linear, in.place + layer.offset, down, weights, layer).a;
        drawn = swfBevelled(object, lit, dark, layer);
        break;
    }
    case SWFLayerKindColorMatrix: {
        float4 straight = object.a > 0.0 ? float4(object.rgb / object.a, object.a) : float4(0.0);
        float4 changed = saturate(straight * layer.matrixRows + layer.matrixAdd);
        drawn = float4(changed.rgb, 1.0) * changed.a;
        break;
    }
    default:
        break;
    }
    // The object's colour transform comes after its filters.
    float3 tinted =
        (drawn.rgb * layer.tintMultiply.rgb + drawn.a * layer.tintAdd.rgb) * layer.tintMultiply.a;
    float alpha = saturate(drawn.a * (layer.tintMultiply.a + layer.tintAdd.a));
    float4 source =
        alpha > 0.0 ? float4(max(tinted, 0.0) / alpha, alpha * layer.opacity) : float4(0.0);
    return swfBlend(source, target, layer.blendMode);
}

/// Stencil-only mask draws: zero premultiplied output leaves the color
/// attachment untouched under the pass's blending, so the mask pipeline needs
/// no color-write-mask special case; only the stencil operation matters.
fragment float4 swfMaskFragment(SWFVertexOut in [[stage_in]])
{
    return float4(0.0);
}
