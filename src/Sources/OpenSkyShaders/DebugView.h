#ifndef DebugView_h
#define DebugView_h

#include "ShaderCommon.h"

// Render debug views. One function constant gates this block: shipping
// pipelines set it false so the branches fold away, and the debug pipelines
// set it true and pick a channel from FrameUniforms.debugMode. Every pipeline
// must define it, because Metal fails validation on an undefined referenced
// constant (Renderer.specializedFragment).

constant bool debugViewActive [[function_constant(FunctionConstantDebugView)]];

/// Everything the debug channels can read about one fragment. Grouped into a
/// struct so each geometry path passes one value rather than six arguments.
struct DebugSurface
{
    float3 worldPosition;
    float3 normal;
    float2 texcoord;
    /// Mip level the diffuse sampler would pick, or 0 for paths with no texture.
    float mipLevel;
    /// RenderLayerBit this draw belongs to.
    uint layerCategory;
};

/// One colour per sun-shadow cascade, grey past the last one (the region the
/// shading leaves unshadowed).
static inline float3 debugCascadeColor(int cascade)
{
    if (cascade == 0) {
        return float3(0.90, 0.25, 0.20);
    }
    if (cascade == 1) {
        return float3(0.30, 0.80, 0.35);
    }
    if (cascade == 2) {
        return float3(0.25, 0.50, 0.95);
    }
    return float3(0.35, 0.35, 0.35);
}

/// One colour per RenderLayerBit. Unknown values stay magenta, which reads as
/// "a draw reached the pass without a layer" rather than as a plausible layer.
static inline float3 debugLayerColor(uint layer)
{
    switch (layer) {
    case RenderLayerBitStatics:
        return float3(0.85, 0.85, 0.85);
    case RenderLayerBitActors:
        return float3(0.95, 0.55, 0.15);
    case RenderLayerBitDistantLOD:
        return float3(0.45, 0.40, 0.70);
    case RenderLayerBitTerrain:
        return float3(0.40, 0.70, 0.35);
    case RenderLayerBitWater:
        return float3(0.20, 0.55, 0.90);
    case RenderLayerBitSky:
        return float3(0.60, 0.80, 0.95);
    case RenderLayerBitGrass:
        return float3(0.65, 0.85, 0.30);
    case RenderLayerBitParticles:
        return float3(0.95, 0.85, 0.35);
    case RenderLayerBitTreeLOD:
        return float3(0.20, 0.55, 0.25);
    default:
        return float3(1.0, 0.0, 1.0);
    }
}

/// The debug channel's colour for one fragment. Opaque by design: a debug view
/// answers "what is here", so a cutout's own alpha must not fade the answer.
static inline float4 debugViewColor(constant FrameUniforms &frame, DebugSurface surface)
{
    switch (frame.debugMode) {
    case DebugViewModeWorldNormals:
        return float4(normalize(surface.normal) * 0.5 + 0.5, 1.0);
    case DebugViewModeTextureCoordinates:
        return float4(fract(surface.texcoord), 0.0, 1.0);
    case DebugViewModeMipLevel: {
        // Fine mips cool, coarse mips warm: a surface that jumps to red at
        // arm's length is sampling a mip far below the one it deserves.
        float ramp = saturate(surface.mipLevel / 8.0);
        return float4(mix(float3(0.15, 0.55, 0.95), float3(0.95, 0.30, 0.10), ramp), 1.0);
    }
    case DebugViewModeShadowCascade:
        return float4(debugCascadeColor(sunShadowCascadeIndex(surface.worldPosition, frame)), 1.0);
    case DebugViewModeLayerCategory:
        return float4(debugLayerColor(surface.layerCategory), 1.0);
    default:
        // Wireframe, and any mode a future channel adds before its shader half
        // lands: a flat bright line colour over the cleared attachment.
        return float4(0.85, 0.92, 1.0, 1.0);
    }
}

#endif
