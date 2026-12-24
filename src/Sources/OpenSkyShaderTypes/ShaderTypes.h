// Types and enum constants shared between Metal shaders and Swift.
// Memory layout is explicit + simd-aligned (AGENTS.md "Coding conventions").

#ifndef ShaderTypes_h
#define ShaderTypes_h

#include "ShaderTypesPrelude.h"

typedef NS_ENUM(EnumBackingType, BufferIndex)
{
    BufferIndexVertices = 0,
    BufferIndexFrameUniforms = 1,
    BufferIndexDrawUniforms = 2,
    /// Terrain-only second vertex stream: two float4 splat weights per vertex.
    BufferIndexTerrainWeights = 3,
    /// Static-mesh instance transforms, tightly packed, bound at the draw
    /// group's base offset so [[instance_id]] (0-based per draw) indexes it.
    BufferIndexInstanceTransforms = 4,
    /// Per-draw array of up to LightingConstantMaxPointLights lights that reach the draw.
    BufferIndexPointLights = 5,
    /// Skinned-mesh second vertex stream: float4 weights + ushort4 indices.
    BufferIndexSkinningAttributes = 6,
    /// Skinned-mesh bind-pose bone matrix array.
    BufferIndexBoneMatrices = 7,
    /// CPU-simulated particle billboard instances, and the decal quads (DecalInstance).
    BufferIndexParticleInstances = 8,
    /// Screen-space UI vertex stream (UIVertex), indexed by [[vertex_id]];
    /// no vertex descriptor, read as a device pointer like particles.
    BufferIndexUIVertices = 9,
    /// Per-frame UI uniforms (UIFrameUniforms): viewport pixel size.
    BufferIndexUIUniforms = 10,
    /// SWF display-list vertex stream (SWFVertex), device pointer indexed by
    /// [[vertex_id]] like the UI stream. Shape meshes bind the static
    /// per-movie buffer; glyph quads bind the per-frame ring.
    BufferIndexSWFVertices = 11,
    /// Per-draw SWF uniforms (SWFDrawUniforms), one 256-byte-aligned slot per
    /// display-list draw.
    BufferIndexSWFUniforms = 12,
    /// World-space debug-overlay vertex stream (OverlayVertex), indexed by [[vertex_id]];
    /// the existing FrameUniforms supplies its world-to-clip transform.
    BufferIndexOverlayVertices = 13,
    /// Per-actor FaceGen position + normal deltas. A separate stream keeps
    /// cached RenderMesh geometry immutable while actors sharing it use
    /// independent expression weights.
    BufferIndexMorphDeltas = 14,
    /// Per-frame image-space composite uniforms (ImageSpaceUniforms). The local map's
    /// image pass, which draws after the grade, binds its LocalMapLookUniforms here.
    BufferIndexImageSpaceUniforms = 15,
    /// One membrane overlay's colors (MembraneUniforms).
    BufferIndexMembraneUniforms = 16,
    /// The scene's instance acceleration structure, for ray-traced sun shadows.
    BufferIndexRayScene = 17,
    /// Temporal upscaling motion pass (UpscaleMotionUniforms).
    BufferIndexMotionUniforms = 18,
    /// Last frame's bone palette, for the motion of a skinned mesh.
    BufferIndexPreviousBoneMatrices = 19,
    /// This frame's and last frame's model matrix per instance (MotionInstance).
    BufferIndexMotionInstances = 20,
    /// Mesh-shader grass (docs/opensky/world/mesh-shader-grass.md): GrassMeshUniforms.
    BufferIndexGrassMeshUniforms = 21,
    /// The group mesh's MeshletBounds array.
    BufferIndexMeshlets = 22,
    /// Mesh vertex indices, per meshlet.
    BufferIndexMeshletVertices = 23,
    /// Three meshlet-local vertex indices (bytes) per triangle.
    BufferIndexMeshletTriangles = 24,
    /// Two atomic counters per frame slot: meshlets tested, meshlets drawn.
    BufferIndexMeshletCounters = 25,
    /// Two atomic counters per frame slot: summed fixed-point log2 luminance, samples.
    BufferIndexImageSpaceLuminance = 26,
    /// MenuSceneVertex array and MenuSceneUniforms of one menu-scene draw.
    BufferIndexMenuSceneVertices = 27,
    BufferIndexMenuSceneUniforms = 28,
    /// PostEffectUniforms of the image-space composite.
    BufferIndexPostEffectUniforms = 29,
    /// One float4 per bone of a skinned mesh: the bone's pivot in skin space, w unused.
    BufferIndexBonePivots = 30,
};

typedef NS_ENUM(EnumBackingType, VertexAttribute)
{
    VertexAttributePosition = 0,
    VertexAttributeColor = 1,
    VertexAttributeNormal = 2,
    VertexAttributeTexcoord = 3,
    /// Splat weights for ATXT layers 0-3 / 4-7 (terrain pipeline only).
    VertexAttributeLayerWeights0 = 4,
    VertexAttributeLayerWeights1 = 5,
    VertexAttributeBoneWeights = 6,
    VertexAttributeBoneIndices = 7,
    VertexAttributeMorphPositionDelta = 8,
    VertexAttributeMorphNormalDelta = 9,
};

typedef NS_ENUM(EnumBackingType, TextureIndex)
{
    TextureIndexDiffuse = 0,
    /// First of TerrainConstantMaxLayers consecutive layer-diffuse slots.
    TextureIndexTerrainLayer0 = 1,
    /// Sun-shadow cascade array (depth2d_array). Sits after the terrain
    /// layer slots 1..TerrainConstantMaxLayers.
    TextureIndexShadowMap = 9,
    /// Single-channel (r8Unorm) screen-space UI glyph/solid atlas. The solid
    /// white texel region backs untextured quads (filled rects/borders).
    TextureIndexUIAtlas = 10,
    /// Current SWF bitmap-fill texture (rgba8Unorm), rebound per draw. A 1x1
    /// white fallback keeps the argument valid for non-bitmap draws.
    TextureIndexSWFBitmap = 11,
    /// SWF gradient ramp atlas: one 256-texel row per gradient fill in the
    /// active movie (rgba8Unorm, straight alpha).
    TextureIndexSWFGradient = 12,
    /// A scene color copy: for refraction shapes, then for the image-space composite.
    TextureIndexSceneColor = 13,
    /// Greyscale palette of an effect shape; the diffuse stands in when it has none.
    TextureIndexEffectPalette = 14,
    /// The scene depth copied before the water and the blended effects draw.
    TextureIndexSceneDepth = 15,
    /// Terrain normal maps (LTEX TXST TX01): the base, then one slot per layer slot.
    TextureIndexTerrainBaseNormal = 16,
    TextureIndexTerrainLayerNormal0 = 17,
    /// Focus shadows and the precipitation occlusion map (depth2d_array). The cascade
    /// array stands in until an option builds it.
    TextureIndexAuxiliaryShadowMap = 26,
    /// A static's directional material: its diffuse map and the edge noise.
    TextureIndexProjectedDiffuse = 27,
    TextureIndexProjectedNoise = 28,
    /// The views of the shadow-casting point lights (depth2d_array, 1 slice a light).
    /// The cascade array stands in until a shadow light builds it.
    TextureIndexPointShadowMap = 29,
    /// The blurred ambient occlusion the post-effect compute passes wrote (r16Float).
    TextureIndexPostOcclusion = 30,
    /// The screen-space indirect light, rgb, the post-effect compute pass wrote.
    TextureIndexPostIndirectLight = 31,
    /// The image-based lens flare, rgb, its compute passes wrote.
    TextureIndexPostImageFlare = 32,
    /// The volumetric light summed along each view ray, a 3D grid over the screen
    /// (docs/skyrim/rendering/post-effects.md#volumetric-light).
    TextureIndexPostVolumetricLight = 33,
    /// The quarter-size bloom the bloom passes blurred, rgb.
    TextureIndexPostBloom = 34,
    /// The quarter-size blurred copy the depth of field mixes in, rgb.
    TextureIndexPostDepthOfField = 35,
    /// The screen-space reflection of lit surfaces, rgb, the post-effect compute pass wrote.
    TextureIndexPostReflection = 36,
    /// The quarter-size copy the full-screen blur passes blurred, rgb.
    TextureIndexPostScreenBlur = 37,
    /// An effect-shader membrane's fill texture and palette.
    TextureIndexMembraneFill = 38,
    TextureIndexMembranePalette = 39,
    /// The local map's fog vertex alphas, r8.
    TextureIndexLocalMapFog = 40,
    /// The holes textures of effect-shader membranes, one per slot, through index 44.
    TextureIndexMembraneHoles = 41,
    /// A lit mesh binds NIF texture-set slot N at index N, over the terrain layer
    /// slots, which only terrain draws read. Every draw binds all of them.
    TextureIndexSurfaceNormal = 1,
    TextureIndexSurfaceGlow = 2,
    TextureIndexSurfaceDetail = 3,
    TextureIndexSurfaceEnvironment = 4,
    TextureIndexSurfaceEnvironmentMask = 5,
    /// The FaceGen tint or the multi-layer inner layer.
    TextureIndexSurfaceLayer = 6,
    TextureIndexSurfaceBackLight = 7,
    /// A decal's height map, in the NIF height slot, which the next lit draw binds again.
    TextureIndexDecalHeight = 3,
    /// Water binds a river cell's flow map and the flow noise in two free surface slots,
    /// and its cube map in the free diffuse slot.
    TextureIndexWaterFlowMap = 4,
    TextureIndexWaterFlowNoise = 5,
    TextureIndexWaterCubeMap = 0,
    /// The flow maps of the cells east, south, and south-east of the river cell.
    TextureIndexWaterFlowEast = 6,
    TextureIndexWaterFlowSouth = 7,
    TextureIndexWaterFlowSouthEast = 8,
    /// Screen blood: the splatter colour and its alpha mask, or the flare alone.
    TextureIndexScreenBloodColor = 0,
    TextureIndexScreenBloodAlpha = 1,
    /// A cloud layer's incoming texture during a weather transition.
    TextureIndexCloudFade = 1,
    /// A movie picture's three planes: luma, then the blue and red chroma.
    TextureIndexMovieLuma = 0,
    TextureIndexMovieChromaBlue = 1,
    TextureIndexMovieChromaRed = 2,
};

/// LAND splat: ATXT layer numbers run 0-7 (UESP LAND), so 8 additional layers
/// above the BTXT base is the format maximum. Vanilla data peaks around 6 per
/// quadrant (docs/skyrim/formats/land.md Verification), so no real data is dropped.
typedef NS_ENUM(EnumBackingType, TerrainConstant)
{
    TerrainConstantMaxLayers = 8,
};

typedef NS_ENUM(EnumBackingType, LightingConstant)
{
    LightingConstantMaxPointLights = 7,
};

typedef NS_ENUM(EnumBackingType, WaterConstant)
{
    WaterConstantMaxRipples = 8,
};

/// Cascaded sun-shadow-map config. CascadeCount also sizes the FrameUniforms
/// cascade arrays; MapResolution is one shadow-array slice edge.
typedef NS_ENUM(EnumBackingType, ShadowConstant)
{
    ShadowConstantCascadeCount = 3,
    /// Slices of the auxiliary array: the focus shadows, then the precipitation view.
    ShadowConstantFocusCount = 4,
    ShadowConstantPrecipitationSlice = 4,
    ShadowConstantAuxiliarySliceCount = 5,
    /// Each auxiliary slice's side; a view draws into its top-left corner.
    ShadowConstantAuxiliarySize = 1024,
    /// The precipitation view's side in texels: the game's 8 units a texel.
    ShadowConstantPrecipitationResolution = 512,
    /// Shadow-casting point lights drawn at once, each with a layer of its own.
    ShadowConstantPointLightCount = 4,
};

typedef NS_ENUM(EnumBackingType, SamplerIndex)
{
    SamplerIndexTrilinear = 0,
    /// Depth-compare sampler for shadow-map PCF lookups.
    SamplerIndexShadowCompare = 1,
    /// Linear clamp-to-edge sampler for the UI glyph/solid atlas.
    SamplerIndexUIAtlas = 2,
    /// Linear repeat sampler for tiled SWF bitmap fills (fill types
    /// 0x40/0x42); clipped fills reuse the UI clamp sampler.
    SamplerIndexSWFRepeat = 3,
};

typedef NS_ENUM(EnumBackingType, FunctionConstantIndex)
{
    FunctionConstantAlphaTest = 0,
    /// Gates the render-debug branch. Shipping pipelines define it as false, so
    /// the branch folds away; debug pipelines define it as true and pick a
    /// channel per frame from FrameUniforms.debugMode.
    FunctionConstantDebugView = 1,
    /// Optional: only the ray-traced shadow pipelines define it, as true.
    FunctionConstantRayTracedShadows = 2,
    /// Optional: the ray-traced pipelines that draw the traced shadow alone.
    FunctionConstantRayShadowView = 3,
    /// Optional: the blended static pipeline, which writes the fragment's alpha.
    FunctionConstantAlphaBlend = 4,
    /// Optional: the pipelines of surfaces that hide what is behind each of their pixels.
    FunctionConstantSolidSurface = 5,
    /// Optional, with the solid one: surfaces with no term outside `ShadingTermSetPlain`.
    FunctionConstantPlainSurface = 6,
};

/// DrawUniforms.effectFlags bits. Zero draws the lit static-mesh path.
typedef NS_ENUM(EnumBackingType, EffectFlag)
{
    EffectFlagEnabled = 1 << 0,
    EffectFlagPaletteColor = 1 << 1,
    EffectFlagPaletteAlpha = 1 << 2,
    EffectFlagFalloff = 1 << 3,
    EffectFlagVertexColors = 1 << 4,
    EffectFlagVertexAlpha = 1 << 5,
    /// Fades by the scene depth behind the fragment: SLSF1 Soft_Effect.
    EffectFlagSoft = 1 << 6,
    /// Scene light tints the colour: SLSF2 Effect_Lighting.
    EffectFlagLit = 1 << 7,
    /// The reference's emittance tints the colour: SLSF1 External_Emittance.
    EffectFlagExternalEmittance = 1 << 8,
    /// The source file is a volume, which samples as transparent black.
    EffectFlagSourceVolume = 1 << 9,
    /// Rain or snow: hidden where the precipitation occlusion map has a roof above it.
    EffectFlagPrecipitation = 1 << 10,
};

/// Lit-mesh shading terms: DrawUniforms.materialFlags says which a material has,
/// FrameUniforms.shadingTerms which the frame allows. docs/skyrim/rendering/surface-shading.md.
typedef NS_ENUM(EnumBackingType, ShadingTerm)
{
    ShadingTermFaceTint = 1 << 0,
    ShadingTermNormalMap = 1 << 1,
    ShadingTermModelSpaceNormals = 1 << 2,
    ShadingTermSpecular = 1 << 3,
    ShadingTermSpecularMap = 1 << 4,
    ShadingTermEmissive = 1 << 5,
    ShadingTermGlowMap = 1 << 6,
    ShadingTermSoftLighting = 1 << 7,
    ShadingTermRimLighting = 1 << 8,
    ShadingTermBackLighting = 1 << 9,
    ShadingTermFaceDetail = 1 << 10,
    ShadingTermEnvironment = 1 << 11,
    ShadingTermEnvironmentMask = 1 << 12,
    ShadingTermParallax = 1 << 13,
    ShadingTermMultiLayer = 1 << 14,
    ShadingTermTintColor = 1 << 15,
    /// Frame-only: vertex colours are gamma-space and get linearised.
    ShadingTermVertexColorGamma = 1 << 16,
    /// Frame-only: add the single ambient colour on top of the directional ambient.
    ShadingTermBaseAmbient = 1 << 17,
    /// The tint colour is a skin tone: it overlays the albedo instead of multiplying it.
    ShadingTermSkinTint = 1 << 18,
    ShadingTermHairSoftLighting = 1 << 19,
    ShadingTermAnisotropicLighting = 1 << 20,
    /// Shows the scene behind, bent by the normal map; fire refraction scrolls the map.
    ShadingTermRefraction = 1 << 27,
    ShadingTermFireRefraction = 1 << 28,
    /// The reflection is lit with the albedo; without it the reflection adds unlit.
    ShadingTermEnvironmentLightFade = 1 << 21,
    ShadingTermExternalEmittance = 1 << 22,
    ShadingTermSparkle = 1 << 23,
    ShadingTermLandscapeNoise = 1 << 24,
    /// Alpha discards whole pixels in a dither pattern instead of blending.
    ShadingTermScreenDoor = 1 << 25,
    /// Frame-only, read on the CPU: draw with each material's depth and decal flags.
    ShadingTermMaterialDrawState = 1 << 26,
    /// Frame-only: soft effects fade where they meet the scene behind them.
    ShadingTermSoftEffect = 1 << 29,
    /// Frame-only: effect-lit effects take the scene light.
    ShadingTermEffectLighting = 1 << 30,
};

typedef NS_ENUM(EnumBackingType, ShadingTermSet)
{
    /// The terms of most walls, floors, and rocks.
    ShadingTermSetPlain = ShadingTermNormalMap | ShadingTermSpecular | ShadingTermVertexColorGamma |
                          ShadingTermBaseAmbient,
};

/// Which channel a render-debug pipeline writes instead of the shaded surface.
/// Chosen per frame through FrameUniforms.debugMode, so all modes share one
/// pipeline per geometry path. Mirrors Swift `RenderDebugMode`.
typedef NS_ENUM(EnumBackingType, DebugViewMode)
{
    /// Shipping shading. Never bound on a debug pipeline; present so the Swift
    /// mirror and this enum agree on every case.
    DebugViewModeOff = 0,
    /// Flat wire colour; the encoder also switches the triangle fill mode.
    DebugViewModeWireframe = 1,
    /// World-space normal mapped from [-1, 1] into [0, 1] RGB.
    DebugViewModeWorldNormals = 2,
    /// Fractional part of the sampled texture coordinate in red/green.
    DebugViewModeTextureCoordinates = 3,
    /// Sampled mip level of the diffuse texture through a coarse-to-fine ramp.
    DebugViewModeMipLevel = 4,
    /// Which sun-shadow cascade shades this fragment, one colour per cascade.
    DebugViewModeShadowCascade = 5,
    /// Which RenderLayerBit the draw belongs to, one colour per layer.
    DebugViewModeLayerCategory = 6,
};

/// The scene role of a draw, matching Swift `RenderLayer` bit for bit. Fixed
/// paths (terrain, water, grass) use a shader constant; the shared
/// static/skinned path uses DrawUniforms.layerCategory.
typedef NS_ENUM(EnumBackingType, RenderLayerBit)
{
    RenderLayerBitStatics = 1,
    RenderLayerBitActors = 2,
    RenderLayerBitDistantLOD = 4,
    RenderLayerBitTerrain = 8,
    RenderLayerBitWater = 16,
    RenderLayerBitSky = 32,
    RenderLayerBitGrass = 64,
    RenderLayerBitParticles = 128,
    RenderLayerBitTreeLOD = 512,
};

// Static-mesh path. World space is Skyrim Z-up
// right-handed at native units (docs/skyrim/world/coordinates.md); view +
// projection fold into viewProjectionMatrix.
typedef struct
{
    matrix_float4x4 viewProjectionMatrix;
    vector_float3 cameraPosition;
    /// Unit vector, direction the sunlight travels (sun -> scene).
    vector_float3 sunDirection;
    vector_float3 sunColor;
    /// The directional term of effect-lit shapes: the weather's effect lighting colour
    /// outdoors, the cell's directional colour inside, times the image space sunlight scale.
    vector_float3 effectLightColor;
    vector_float3 ambientColor;
    vector_float3 directionalAmbientPositiveX;
    vector_float3 directionalAmbientNegativeX;
    vector_float3 directionalAmbientPositiveY;
    vector_float3 directionalAmbientNegativeY;
    vector_float3 directionalAmbientPositiveZ;
    vector_float3 directionalAmbientNegativeZ;
    vector_float3 fogNearColor;
    vector_float3 fogFarColor;
    /// x=near, y=far, z=power, w=maximum opacity.
    vector_float4 fogDistances;
    unsigned int fogEnabled;
    /// Procedural sky clock, 0..<24. Renderer parameter, default 13:00.
    float timeOfDayHours;
    /// Deterministic frame time for animated water.
    float animationTime;
    /// World -> light-clip transform per sun-shadow cascade. Valid only when
    /// shadowsEnabled != 0.
    matrix_float4x4 shadowViewProjections[ShadowConstantCascadeCount];
    /// Per-cascade far bound (view-space depth along cameraForward), padded
    /// with the last real bound. Mirrors ShadowCascadeMath.cascadeIndex.
    vector_float4 shadowCascadeSplits;
    /// Unit camera forward in world space — cascade selection projects the
    /// receiver onto it (matches the view matrix actually rendered).
    vector_float3 cameraForward;
    /// 0 -> shaders skip shadow sampling entirely (map may be stale/empty).
    unsigned int shadowsEnabled;
    /// 1.0 / the shadow map width — PCF tap offset in UV space.
    float shadowInverseResolution;
    /// PCF kernel radius: 0 -> one hardware depth-compare tap; r > 0 -> a
    /// (2r+1)^2 tap box (1 gives 3x3). Read only when shadowsEnabled != 0.
    unsigned int shadowSampleRadius;
    /// 0 -> skyFragment uses its procedural time-of-day palette;
    /// 1 -> it uses the blended weather sky palette below; 2 -> the same, and the
    /// textured sun and glare stand in for the drawn disc and glow.
    unsigned int weatherSkyEnabled;
    /// Weather sky palette, already time-of-day + transition blended on the
    /// CPU (WTHR NAM0 sky-upper/lower/horizon and sun/sun-glare tints).
    vector_float3 weatherSkyUpperColor;
    vector_float3 weatherSkyLowerColor;
    vector_float3 weatherHorizonColor;
    vector_float3 weatherSunColor;
    vector_float3 weatherGlareColor;
    /// Camera basis for world-space particle billboards.
    vector_float3 cameraRight;
    vector_float3 cameraUp;
    /// x the grass wind strength after the user wind scale; grass sways along world +Y.
    vector_float2 grassWind;
    /// x=fade start, y=hard draw distance in world units.
    vector_float2 grassFadeDistances;
    /// Leaf motion: x camera distance where leaves start to slow, y where they stop; z the tree
    /// clock in seconds, which moves leaves and bones.
    vector_float4 treeWind;
    /// DebugViewMode for this frame. Read only by pipelines that define
    /// FunctionConstantDebugView; DebugViewModeOff outside the Render Debug section.
    unsigned int debugMode;
    /// ShadingTerm bits the frame allows; each can be turned off.
    unsigned int shadingTerms;
    /// x, y: projection m22 and m32, to turn stored depth into view depth. z: 1 when
    /// the scene depth copy is bound at TextureIndexSceneDepth.
    vector_float4 sceneDepthUnproject;
    /// Brightening the noise term gives generated terrain LOD: x = gain, y = exponent, in gamma.
    vector_float2 terrainLODBrightening;
    /// World to the top-down occlusion view: xy to clip, z to depth from its top.
    matrix_float4x4 precipitationOcclusion;
    /// 1 when the occlusion slice of the auxiliary shadow array holds this frame's roofs.
    unsigned int precipitationOcclusionEnabled;
    /// World to each focus shadow's clip space; the first `focusShadowCount` are drawn.
    matrix_float4x4 focusShadowViewProjections[ShadowConstantFocusCount];
    /// How dark each focus shadow may make a point, by its actor's distance.
    vector_float4 focusShadowStrengths;
    /// The share of the slice's side each focus view drew into.
    vector_float4 focusShadowExtents;
    unsigned int focusShadowCount;
    /// Receiver depth bias of the focus views, in their depth units.
    float focusShadowBias;
    /// 1: the water reflects the scene colour copy bound at TextureIndexSceneColor.
    unsigned int screenSpaceReflections;
    /// Character light on actors: x facing weight, y fill weight, z strength from the
    /// scene luminance; all 0 when off.
    vector_float4 characterLight;
    /// Grass light: rgb the sun colour without the image space sunlight scale, w the
    /// grass output scale (1/1.2, or 1 with no fog distance).
    vector_float4 grassLight;
    /// 1: the game's composite runs on this frame, so snow gets its sheen.
    unsigned int snowRim;
    /// The scale at the end of the surface shader: 1/1.2 in the world, 1 in the interface scene.
    float litOutputScale;
} FrameUniforms;

/// Per-group material scalars for one instanced static-mesh draw, shared by every
/// instance. Matrices are in InstanceTransform. Lives in the per-draw uniform ring.
typedef struct
{
    vector_float2 uvOffset;
    vector_float2 uvScale;
    /// Material opacity multiplier (NIF BSLightingShaderProperty alpha).
    float materialAlpha;
    /// Alpha-test cutoff in [0, 1]; used only by the alpha-test variant.
    float alphaThreshold;
    unsigned int pointLightCount;
    unsigned int receivesShadows;
    /// RenderLayerBit of this draw's group. Statics, actors, and distant LOD
    /// share one pipeline pair, so the role cannot be a shader constant there.
    unsigned int layerCategory;
    /// EffectFlag bits; the effect fields below are read only when set.
    unsigned int effectFlags;
    /// BSEffectShaderProperty base color; its scale is effectBaseColorScale.
    vector_float4 effectBaseColor;
    /// Falloff start and stop cosines, then start and stop opacity.
    vector_float4 effectFalloff;
    float effectBaseColorScale;
    /// Depth in world units over which a soft effect fades in.
    float effectSoftDepth;
    /// Share of the scene light an effect-lit shape takes, 0 to 1.
    float effectLightingInfluence;
    /// 0 no additive blend; 1 the colour times its alpha adds; 2 the colour adds as is.
    unsigned int additiveBlend;
    /// ShadingTerm bits this material has.
    unsigned int materialFlags;
    /// 1: the snow subsurface pass follows and adds the snow sheen from the scene alpha.
    unsigned int packsSnow;
    /// rgb specular colour times strength, a glossiness.
    vector_float4 specular;
    /// rgb emissive colour, a its multiple.
    vector_float4 emissive;
    /// x soft-light wrap, y rim power, z environment scale, w refraction strength.
    vector_float4 lightingEffects;
    /// rgb skin or hair tint colour.
    vector_float4 tintColor;
    /// x inner thickness, y refraction scale, zw inner texture scale. A sparkle
    /// shape stores its four sparkle parameters here instead: size, power, density,
    /// and highlight power.
    vector_float4 multiLayer;
    /// Directional material: xyz the world direction, w the cosine of its max angle.
    vector_float4 projectedDirection;
    /// x falloff scale, y falloff bias, z texture tile in units, w the mode bits of
    /// RenderProjectedMaterial.mode: the kind in bits 0-1, the snow bits 4, 8, 16, and 32
    /// for an overlay without a texture.
    vector_float4 projectedParameters;
    /// rgb single-pass colour, or x the overlay's normal dampener; a noise tile in units.
    vector_float4 projectedColor;
    /// Tree leaves: x 1 on the tree's clock, y unused, z leaf amplitude, w leaf frequency.
    /// A w above 0 marks the vertex alpha as the leaf's wind weight (docs/skyrim/world/trees.md).
    vector_float4 windMotion;
    /// Skinned tree bones: x front, y back, z side amplitude in radians, w the length of the
    /// tree's list of moving bones, 0 when none moves.
    vector_float4 treeBoneAmplitude;
    /// Skinned tree bones: x front, y back, z side frequency, w unused.
    vector_float4 treeBoneFrequency;
    /// Skinned tree bones: xyz the centre of the tree's bounds in the mesh's frame, w its
    /// level of detail value per unit of distance to the camera.
    vector_float4 treeBoneShare;
    /// A rigid shape below an NiBillboardNode: xyz the node's position in the shape's
    /// frame, w its BillboardMode plus 1, or 0 for none (docs/opensky/rendering/scene-drawing.md).
    vector_float4 billboardPivot;
    /// The billboard node's rest rotation in the shape's frame, a quaternion (xyz, w).
    vector_float4 billboardRotation;
} DrawUniforms;

typedef struct
{
    /// xyz world position, w radius.
    vector_float4 positionRadius;
    /// rgb radiance, w radial falloff exponent.
    vector_float4 colorFalloff;
    /// x its slice at TextureIndexPointShadowMap, or -1 for none. For a spot: y near plane,
    /// z far plane, w receiver offset along the normal, in world units.
    vector_float4 shadow;
    /// xyz the shadow view's axis, the light's local +X; w 0 omni, 1 hemisphere, 2 spot.
    vector_float4 shadowAxis;
    /// xyz the light's local +Y, the up axis of a paraboloid view.
    vector_float4 shadowUp;
    /// x tangent of a spot's half angle, y its edge exponent, z the depth bias in world
    /// units, w the shadow distance the light fades out by, 0 when it does not fade.
    vector_float4 shadowCone;
} PointLightUniform;

/// Per-INSTANCE transforms for the static-mesh path, in a tightly packed
/// device-address array (stride = struct size: 160 bytes). The vertex shader
/// indexes it with [[instance_id]] from the group's base offset.
typedef struct
{
    matrix_float4x4 modelMatrix;
    /// Inverse-transpose of modelMatrix: transforms normals to world space.
    matrix_float4x4 normalMatrix;
    /// rgb LAND/GRAS tint. On a static: rgb its reference's emittance, a 1 when set.
    vector_float4 instanceColor;
    /// Grass: x=wave period, y=motion phase. Mesh: x=holes reference, y=holes slot + 1 or 0;
    /// z=effect dimming, 0 none to 1 unseen; w=fade-out, 0 whole to 1 gone.
    vector_float4 grassParameters;
} InstanceTransform;

/// Terrain splat path (docs/opensky/rendering/scene-drawing.md): one draw per quadrant blends the
/// BTXT base with up to TerrainConstantMaxLayers ATXT diffuses by per-vertex
/// VTXT weights. Shares the DrawUniforms ring (both fit one 256-byte slot).
typedef struct
{
    matrix_float4x4 modelMatrix;
    /// Inverse-transpose of modelMatrix: transforms normals to world space.
    matrix_float4x4 normalMatrix;
    vector_float2 uvOffset;
    vector_float2 uvScale;
    /// Bound ATXT layer count, <= TerrainConstantMaxLayers.
    unsigned int layerCount;
    unsigned int pointLightCount;
    /// 0 shades with the vertex normal alone.
    unsigned int normalMapsEnabled;
    /// Bit n: layer n takes the snow shading; bit TerrainConstantMaxLayers: the base.
    /// 0 while the improved snow option is off.
    unsigned int snowLayers;
    /// LTEX `SNAM` of layers 0-3 and 4-7, blended by the layer weights into one exponent.
    vector_float4 layerSpecularPowers0;
    vector_float4 layerSpecularPowers1;
    float baseSpecularPower;
    /// As in DrawUniforms.
    unsigned int packsSnow;
} TerrainDrawUniforms;

#include "CullingShaderTypes.h"
#include "GrassShaderTypes.h"
#include "ShadowShaderTypes.h"
#include "WaterShaderTypes.h"
#include "EffectShaderTypes.h"
#include "ScreenShaderTypes.h"
#include "MenuSceneShaderTypes.h"

#endif /* ShaderTypes_h */
