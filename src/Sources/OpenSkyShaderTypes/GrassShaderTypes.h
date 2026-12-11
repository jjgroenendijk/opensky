// Grass draw types shared between Metal shaders and Swift. ShaderTypes.h includes this
// file after the constants it uses.

#ifndef GrassShaderTypes_h
#define GrassShaderTypes_h

#include "ShaderTypes.h"

/// Per-GROUP GRAS material + mesh-height controls. Fade/wind are per-frame;
/// color, motion phase, and wave period are per instance.
typedef struct
{
    vector_float2 uvOffset;
    vector_float2 uvScale;
    float materialAlpha;
    float alphaThreshold;
    float modelMinimumZ;
    float inverseModelHeight;
    unsigned int receivesShadows;
} GrassDrawUniforms;

/// One meshlet of a grass mesh, in mesh space (48 bytes).
typedef struct
{
    /// xyz bounding sphere center, w radius.
    vector_float4 centerRadius;
    /// xyz mean triangle facing, w cone cutoff; -1 never culls by facing.
    vector_float4 coneAxisCutoff;
    unsigned int vertexOffset;
    unsigned int vertexCount;
    unsigned int triangleOffset;
    unsigned int triangleCount;
} MeshletBounds;

/// Per-GROUP object-stage culling inputs for mesh-shader grass.
typedef struct
{
    /// The unjittered frustum: left, right, bottom, top, near, far; xyz normal, w distance.
    vector_float4 frustumPlanes[6];
    unsigned int meshletCount;
    /// 1 when the material is one-sided, so the normal cone may cull.
    unsigned int cullBackfaces;
    /// World units the wind can move a blade; widens every sphere.
    float swayPadding;
    /// Index of this frame slot's first counter in BufferIndexMeshletCounters.
    unsigned int counterBase;
    /// The mesh's vertex count; the mesh stage clamps every index below it.
    unsigned int vertexCount;
    /// Instances in this draw; the object stage tests every instance-meshlet pair.
    unsigned int instanceCount;
} GrassMeshUniforms;

#endif /* GrassShaderTypes_h */
