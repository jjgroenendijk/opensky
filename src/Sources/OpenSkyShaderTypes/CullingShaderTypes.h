// GPU culling and temporal upscaling motion types, shared between Metal shaders and
// Swift. ShaderTypes.h includes this file after `InstanceTransform`, which it uses.

#ifndef CullingShaderTypes_h
#define CullingShaderTypes_h

#include "ShaderTypes.h"

/// GPU frustum culling (docs/opensky/rendering/gpu-culling.md): compute buffer slots.
typedef NS_ENUM(EnumBackingType, CullBufferIndex)
{
    CullBufferIndexInstances = 0,
    CullBufferIndexParameters = 1,
    CullBufferIndexOutput = 2,
    CullBufferIndexArguments = 3,
    /// Room-culled counter, then the visible-room bitset (docs/opensky/rendering/room-portal-culling.md).
    CullBufferIndexRooms = 4,
    /// One `vector_float2` per instance: the fade amount (below 0 before the first
    /// frame) and 1 while it fades out. Mirrors `ReferenceFadeState`.
    CullBufferIndexFadeStates = 5,
};

typedef NS_ENUM(EnumBackingType, CullConstant)
{
    /// 32-bit words in one MTLDrawIndexedPrimitivesIndirectArguments; instance count is word 1.
    CullConstantArgumentWords = 5,
    CullConstantThreadgroupWidth = 64,
};

/// One static instance the cull pass tests, written once per scene.
typedef struct
{
    InstanceTransform transform;
    /// World AABB. boundsMax.w is 1 when the instance has bounds, 0 when it is never culled.
    /// boundsMin.w is the `ReferenceFadeCategory` raw value.
    vector_float4 boundsMin;
    vector_float4 boundsMax;
    /// World AABB of the mesh's `BSMultiBoundNode`. multiBoundMax.w is 1 when it has one.
    vector_float4 multiBoundMin;
    vector_float4 multiBoundMax;
    /// Indirect-argument entry the survivor counts into.
    unsigned int group;
    /// First output slot of the group.
    unsigned int outputBase;
    /// Interior room index; 0xFFFFFFFF when the instance is in no single room.
    unsigned int room;
    /// 1 for a lit decal shape without `No_Fade`, which also fades by its own distance.
    unsigned int fadesAsDecal;
} CullInstance;

/// One view's frustum planes, inward-facing, as `Frustum` builds them.
typedef struct
{
    vector_float4 planes[6];
    /// xyz the camera; w the factor each distance is multiplied by, 0 for no fades.
    vector_float4 fadeViewer;
    /// `ReferenceFadeDistances.shaderScales`.
    vector_float4 fadeScales;
    unsigned int instanceCount;
    /// Words in the room bitset; 0 turns room culling off for this view.
    unsigned int roomWordCount;
    /// Seconds the fades advance; only the camera view writes them.
    float fadeSeconds;
    /// 1 for the camera view, which steps the fades; 0 for a view that reads them.
    unsigned int advancesFades;
} CullParameters;

/// Temporal upscaling (docs/opensky/rendering/upscaling.md). Motion is last frame's screen
/// position minus this frame's, in texture coordinates, with the jitter removed.
typedef struct
{
    /// Undoes this frame's jittered view-projection, from depth to world.
    matrix_float4x4 inverseJitteredViewProjection;
    matrix_float4x4 viewProjection;
    matrix_float4x4 previousViewProjection;
    /// Depth below this is the first-person arms, which move with the camera.
    float nearDepthLimit;
    /// 1 on a frame that starts the upscaler's history over, else 0.
    float resetsHistory;
    /// 1 while the animation clock runs, so water and effects change without motion.
    float surfacesAnimate;
    float padding2;
    /// Last frame's tree wind, grass wind, and animation time, for wind-moved vertices.
    vector_float4 previousTreeWind;
    vector_float2 previousGrassWind;
    float previousAnimationTime;
    float padding3;
} UpscaleMotionUniforms;

/// The bits a scene draw sets in the stencil. The SWF clip counts use the bits below them.
typedef NS_ENUM(EnumBackingType, StencilBit)
{
    /// Water and blended surfaces, which the thin-feature hold leaves alone.
    StencilBitHeldOut = 0x40,
    /// A skinned mesh, which keeps skin decals on the body.
    StencilBitSkin = 0x80,
};

/// The textures of the thin-feature hold after the temporal scaler, in its own table.
typedef NS_ENUM(EnumBackingType, ThinHoldTextureIndex)
{
    ThinHoldTextureIndexScaled = 0,
    ThinHoldTextureIndexHistory = 1,
    ThinHoldTextureIndexMotion = 2,
    ThinHoldTextureIndexStencil = 3,
    ThinHoldTextureIndexReactive = 4,
    ThinHoldTextureIndexOutput = 5,
};

typedef struct
{
    matrix_float4x4 current;
    matrix_float4x4 previous;
} MotionInstance;

#endif /* CullingShaderTypes_h */
