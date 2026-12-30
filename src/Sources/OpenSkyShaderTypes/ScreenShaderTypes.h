// Screen-space types shared between Metal shaders and Swift: UI, overlay, SWF,
// and the full-screen passes. ShaderTypes.h includes this file.

#ifndef ScreenShaderTypes_h
#define ScreenShaderTypes_h

#include "ShaderTypesPrelude.h"

/// One screen-space UI vertex. Position is in framebuffer pixels (origin
/// top-left, y down); the vertex shader maps it to NDC via UIFrameUniforms.
/// uv samples the r8 atlas (white texel -> solid fill, glyph cell -> text).
/// color is straight (non-premultiplied) RGBA; the fragment premultiplies.
typedef struct
{
    vector_float2 position;
    vector_float2 uv;
    vector_float4 color;
} UIVertex;

/// Per-frame UI uniforms. viewportSize is the framebuffer pixel size the
/// vertex shader divides by to reach NDC.
typedef struct
{
    vector_float2 viewportSize;
} UIFrameUniforms;

/// One world-space debug-overlay vertex. Position stays in engine coordinates
/// and FrameUniforms.viewProjectionMatrix maps it to clip space. Color is
/// straight RGBA; the fragment shader premultiplies before blending.
typedef struct
{
    vector_float3 position;
    vector_float4 color;
} OverlayVertex;

/// How the SWF fragment shader resolves a draw's color.
typedef NS_ENUM(EnumBackingType, SWFFillMode)
{
    /// baseColor as-is (solid fill).
    SWFFillModeSolid = 0,
    /// Sample the per-draw bitmap texture at the fill-space position.
    SWFFillModeBitmap = 1,
    /// baseColor with alpha scaled by the UI glyph atlas coverage at uv.
    SWFFillModeGlyph = 2,
    /// Sample the gradient ramp at the linear-gradient parameter.
    SWFFillModeLinearGradient = 3,
    /// Sample the gradient ramp at the radial-gradient parameter.
    SWFFillModeRadialGradient = 4,
    /// Radial, measured from the focal point on the x axis (gradientFocal).
    SWFFillModeFocalRadialGradient = 5,
};

/// GRADIENT SpreadMode (SWF spec v19 p. 135) applied to the ramp parameter.
typedef NS_ENUM(EnumBackingType, SWFGradientSpread)
{
    SWFGradientSpreadPad = 0,
    SWFGradientSpreadReflect = 1,
    SWFGradientSpreadRepeat = 2,
};

/// One SWF display-list vertex. Shape meshes carry twip-space positions with
/// unused uv; glyph quads carry framebuffer-pixel positions with UI-atlas uv.
/// The per-draw transform maps either space to clip coordinates.
typedef struct
{
    vector_float2 position;
    vector_float2 uv;
} SWFVertex;

/// Per-draw uniforms for one SWF display-list draw. Both 2x3 affine
/// transforms are stored as a rotation/scale block (a, b, c, d) plus a
/// translation: out.x = a*x + c*y + tx, out.y = b*x + d*y + ty.
typedef struct
{
    /// Vertex space -> clip (NDC) transform: the concatenated
    /// place-matrix -> movie -> viewport -> NDC mapping.
    vector_float4 transformRotation;
    vector_float2 transformTranslation;
    /// Vertex space -> fill space: bitmap fills reach normalized 0..1 texture
    /// coordinates, gradient fills reach the -1..1 gradient square.
    vector_float4 fillRotation;
    vector_float2 fillTranslation;
    /// CXFORM terms in the straight-alpha 0..1 domain: multiply then add.
    vector_float4 colorMultiply;
    vector_float4 colorAdd;
    /// Straight-alpha fill color for solid fills and glyph text.
    vector_float4 baseColor;
    /// Ramp-row v coordinate for gradient fills.
    float gradientV;
    /// FOCALGRADIENT FocalPoint, -1..1 along the gradient square's x axis.
    float gradientFocal;
    /// SWFFillMode.
    unsigned int fillMode;
    /// SWFGradientSpread for gradient fills.
    unsigned int gradientSpread;
    /// 1 -> the bound bitmap texture stores premultiplied alpha (Lossless2
    /// ARGB); the shader unpremultiplies before applying the CXFORM.
    unsigned int sourcePremultiplied;
    /// 1 -> tiled bitmap fill (repeat sampler), 0 -> clipped (clamp).
    unsigned int bitmapTiled;
    /// Nine-slice centre in vertex space: min x, min y, max x, max y.
    vector_float4 scaleGrid;
    /// The sprite bounds the nine-slice corners stay anchored to.
    vector_float4 scaleGridBounds;
    /// The sprite scale the corners undo; 0 means the draw has no grid.
    vector_float2 scaleGridScale;
    /// SWFBlend: 0 normal, 1 multiply, 2 lighten, 3 darken, 4 add, 5 subtract.
    unsigned int blendMode;
} SWFDrawUniforms;

/// What the second draw of a filtered SWF layer does with the layer's picture.
typedef NS_ENUM(EnumBackingType, SWFLayerKind)
{
    SWFLayerKindPlain = 0,
    SWFLayerKindShadow = 1,
    SWFLayerKindBlur = 2,
    SWFLayerKindBevel = 3,
    SWFLayerKindColorMatrix = 4,
};

/// Bits of SWFLayerUniforms.flags.
typedef NS_ENUM(EnumBackingType, SWFLayerFlag)
{
    SWFLayerFlagInner = 1,
    SWFLayerFlagKnockout = 2,
    SWFLayerFlagHidesObject = 4,
};

/// One pass over a SWF layer's box: half of its blur, or its filter and mix. It takes a slot
/// of the same ring as SWFDrawUniforms.
typedef struct
{
    /// The quad's top left and bottom right corners in clip space.
    vector_float4 clipRect;
    /// The layer's box in the layer textures: top left and bottom right, in pixels.
    vector_float4 layerRect;
    /// RGBA of a shadow, a glow, or a bevel's dark side, and of its light side. The game adds
    /// them at full value: the alpha only covers what lies behind.
    vector_float4 color;
    vector_float4 highlight;
    /// A colour matrix: one column here holds one row of the filter, 0 to 1 in and out.
    matrix_float4x4 matrixRows;
    vector_float4 matrixAdd;
    /// The colour transform of the finished picture.
    vector_float4 tintMultiply;
    vector_float4 tintAdd;
    /// How far a shadow or a bevel moves, in pixels.
    vector_float2 offset;
    float strength;
    /// Fades the finished picture.
    float opacity;
    /// The blur's weights in the vertex buffer: the first vertex, how many weights from the
    /// middle outwards, and the pixels between two samples.
    unsigned int kernelStart;
    unsigned int kernelCount;
    float kernelStep;
    /// SWFLayerKind.
    unsigned int kind;
    unsigned int flags;
    /// SWFBlend.
    unsigned int blendMode;
} SWFLayerUniforms;

/// The image-space composite (docs/skyrim/rendering/image-space.md). Colors are linear.
typedef struct
{
    /// rgb tint color, a tint amount.
    vector_float4 tint;
    /// rgb fade color, a fade amount.
    vector_float4 fade;
    /// saturation, brightness, contrast, full-screen blur radius (0 is off; the Gaussian has
    /// 2 x ceil(radius) + 1 taps in quarter-size texels, at most 15).
    vector_float4 grading;
    /// x double-vision strength, y unused, zw radial blur centre in UV.
    vector_float4 extra;
    /// x unused, y white point (0 is none), z 1 to measure luminance and 2 to tone map too,
    /// w the display headroom (1 keeps the output at most white).
    vector_float4 toneMapping;
    /// The adapted luminance X of each screen quarter: top left, top right, bottom left,
    /// bottom right. The contrast pivots around it.
    vector_float4 quarterPivot;
    /// The exposure Y / X of each screen quarter, in the same order.
    vector_float4 quarterExposure;
    /// Radial blur: strength, ramp up, start, ramp down.
    vector_float4 radialBlur;
    /// x radial blur down start, y radial taps N on each side of the pixel, z the share
    /// of the blur's reach between two taps; w unused.
    vector_float4 blur;
    /// Bloom: radius 1 to 7 in quarter-size texels, threshold, scale, receive threshold.
    /// Off at scale 0.
    vector_float4 bloom;
} ImageSpaceUniforms;

/// PostEffectUniforms.effects bits: the screen-space effects the composite draws.
typedef NS_ENUM(EnumBackingType, PostEffectFlag)
{
    PostEffectFlagVolumetricLight = 1 << 1,
    PostEffectFlagDepthOfField = 1 << 2,
    PostEffectFlagAntiAliasing = 1 << 4,
    PostEffectFlagIndirectLight = 1 << 5,
    PostEffectFlagImageFlare = 1 << 6,
    PostEffectFlagReflection = 1 << 7,
    PostEffectFlagSnowSparkles = 1 << 8,
};

/// The textures of the post-effect compute passes, in their own argument table.
typedef NS_ENUM(EnumBackingType, PostComputeTextureIndex)
{
    PostComputeTextureIndexDepth = 0,
    PostComputeTextureIndexScene = 1,
    PostComputeTextureIndexHistory = 2,
    PostComputeTextureIndexSource = 3,
    PostComputeTextureIndexOutput = 4,
    /// The world normal of each pixel, which the normal pass writes once a frame.
    PostComputeTextureIndexNormal = 5,
    /// The sun cascades, for the volumetric light grid.
    PostComputeTextureIndexShadowMap = 6,
    /// The scene depth at a half to a sixteenth of the size, one mip each, for the
    /// indirect light taps.
    PostComputeTextureIndexDepthPyramid = 7,
    /// The volumetric light grid, for the full-size apply pass.
    PostComputeTextureIndexVolumetricGrid = 8,
    /// The motion vectors: last frame's place minus this frame's, in texture units.
    PostComputeTextureIndexMotion = 9,
};

/// The ambient occlusion (docs/skyrim/rendering/ambient-occlusion.md#the-games-occlusion-steps).
typedef struct
{
    /// Turns a view-space direction into a world direction.
    matrix_float4x4 viewToWorld;
    /// xy: projection m00 and m11; zw the shift of the jitter in clip space.
    vector_float4 projection;
    /// xy: view depth = y / (stored depth + x); z the nearest view depth a tap may have;
    /// w a frame counter that turns the taps.
    vector_float4 viewDepth;
    /// x radius in world units, y intensity over radius^6, z bias, w contrast exponent.
    vector_float4 taps;
    /// x value ramp, y depth ramp, z 1 when the history holds last frame, w unused.
    vector_float4 history;
} OcclusionUniforms;

/// The screen-space effects of the image-space composite (docs/skyrim/rendering/post-effects.md).
typedef struct
{
    /// Clip space back to world space, to rebuild a pixel's position from its depth.
    matrix_float4x4 inverseViewProjection;
    /// x VOLI intensity, y 1 when last frame's volumetric light is in the history, z VOLI
    /// sampling range factor, w phase asymmetry.
    vector_float4 volumetricLight;
    /// VOLI: rgb the record colour times its share, w the share of the sun colour.
    vector_float4 volumetricColour;
    /// VOLI density noise: x share, y cell size in world units; zw unused.
    vector_float4 volumetricDensity;
    /// xyz how far the density noise moved, in world units; w unused.
    vector_float4 volumetricDrift;
    /// VOLI: x the share of the forward phase against an even one, y the game's near
    /// plane in world units; zw unused.
    vector_float4 volumetricPhase;
    /// x strength, y clear distance, z distance where the blur is full, w unused.
    vector_float4 depthOfField;
    /// x 1 blurs the sky, y the blurred sides (`DepthOfFieldSides`), z 1 when the focus
    /// follows the view centre, w the centre's weight in that focus.
    vector_float4 depthOfFieldMode;
    /// The `WATR` under-water fog, applied after the grade: rgb the shallow colour times the
    /// weather's water multiplier, a display value; w 1 when the camera is under water.
    vector_float4 underwaterFogColour;
    /// x the fog near plane, y the far plane, along the view axis; zw unused.
    vector_float4 underwaterFog;
    /// xyz the camera, w a frame counter that turns the indirect light taps.
    vector_float4 camera;
    /// Indirect light: x radius, y strength, z bias, w 1 when its history holds last frame.
    vector_float4 indirectLight;
    /// Image-based lens flare: x 1 when its history holds last frame; yzw unused.
    vector_float4 imageFlare;
    /// This frame's view-projection, to step a reflected ray across the screen.
    matrix_float4x4 viewProjection;
    /// PostEffectFlag bits.
    unsigned int effects;
} PostEffectUniforms;

/// MembraneUniforms.flags bits.
typedef NS_ENUM(EnumBackingType, MembraneFlag)
{
    /// The fill texture (`ICON`) is bound.
    MembraneFlagFillTexture = 1,
    /// The palette (`NAM8`) gives the colour.
    MembraneFlagPaletteColor = 2,
    /// The palette gives the alpha.
    MembraneFlagPaletteAlpha = 4,
};

/// One effect-shader membrane drawn additively over its target's meshes
/// (docs/skyrim/formats/effect-shaders.md, "How the game draws a membrane"). Colors are linear.
typedef struct
{
    /// rgb fill colour; a the fill alpha.
    vector_float4 fill;
    /// rgb edge colour; a the edge falloff exponent.
    vector_float4 edge;
    /// xy the fill texture scale; zw the scroll offset.
    vector_float4 uv;
    /// x the edge alpha, y the holes reference 0 to 1, z the palette row, w the colour scale.
    vector_float4 params;
    /// MembraneFlag bits.
    unsigned int flags;
} MembraneUniforms;

/// The local map's image pass (docs/skyrim/ui/local-map.md): the world point under
/// a screen uv is `origin + uv.x * acrossU + uv.y * acrossV`.
typedef struct
{
    /// xy the world point at uv (0, 0); zw its change across u.
    vector_float4 worldAtOrigin;
    /// xy the change of the world point across v.
    vector_float4 worldAcrossV;
    /// xy the fog grid's first vertex in world units; zw one over the vertex spacing.
    vector_float4 fogGrid;
    /// xy the fog grid's columns and rows; z 1 when the grid draws.
    vector_float4 fogSize;
} LocalMapLookUniforms;

#endif /* ScreenShaderTypes_h */
