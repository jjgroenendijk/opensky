// Sun shadow draw types shared between Metal shaders and Swift. ShaderTypes.h includes this
// file after the constants it uses.

#ifndef ShadowShaderTypes_h
#define ShadowShaderTypes_h

#include "ShaderTypes.h"

/// Per-draw slot for the sun-shadow depth pre-pass; fits one 256-byte uniform
/// ring slot. modelMatrix is for the terrain caster; static and skinned
/// casters use the instance/bone path. uv and alphaThreshold drive the
/// alpha-test discard.
typedef struct
{
    matrix_float4x4 lightViewProjection;
    matrix_float4x4 modelMatrix;
    vector_float2 uvOffset;
    vector_float2 uvScale;
    float alphaThreshold;
    /// 1 when a paraboloid view's alpha test takes the vertex alpha, 0 when it leaves it out.
    float vertexAlphaShare;
    /// As DrawUniforms.treeBoneAmplitude.
    vector_float4 treeBoneAmplitude;
    /// As DrawUniforms.treeBoneFrequency, with the tree clock in w.
    vector_float4 treeBoneFrequency;
    /// As DrawUniforms.treeBoneShare.
    vector_float4 treeBoneShare;
    /// xyz the player's camera, which picks how many bones move.
    vector_float4 cameraPosition;
} ShadowDrawUniforms;

#endif /* ShadowShaderTypes_h */
