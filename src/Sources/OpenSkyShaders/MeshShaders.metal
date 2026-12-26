#include "ShaderCommon.h"
#include "SurfaceShading.h"
#include "EffectShading.h"
#include "ProjectedMaterial.h"
#include "SnowShading.h"
#include "MeshRefraction.h"
#include "BillboardTurn.h"
#include "TreeWind.h"

// Static-mesh path: diffuse * (directional sun + ambient),
// vertex color as tint (Skyrim bakes AO there). Alpha-test pipeline variant
// selected via function constant so opaque draws pay nothing for it.

constant bool alphaTestEnabled [[function_constant(FunctionConstantAlphaTest)]];
// Optional: only the blended static pipeline defines it. The others write alpha 1.
constant bool alphaBlendValue [[function_constant(FunctionConstantAlphaBlend)]];
constant bool alphaBlendEnabled = is_function_constant_defined(alphaBlendValue) && alphaBlendValue;
// Optional: a surface that never drops a pixel. One `discard_fragment` in a pipeline stops
// the GPU from skipping the pixels that a nearer surface hides.
constant bool solidValue [[function_constant(FunctionConstantSolidSurface)]];
constant bool solidSurface = is_function_constant_defined(solidValue) && solidValue;
// Optional: a solid static surface with ordinary terms only, so the rest compiles away.
constant bool plainValue [[function_constant(FunctionConstantPlainSurface)]];
constant bool plainSurface = is_function_constant_defined(plainValue) && plainValue;

// The game's distant terrain noise (docs/skyrim/rendering/surface-shading.md): bright texels keep
// more of a fixed 0.37, so snow is not speckled. Generated blocks first take the Creation
// Kit's brightening, `gain x source^exponent` in gamma, which vanilla blocks already hold.
static inline float3 landscapeNoiseAlbedo(float3 albedo, float noise, float2 brightening)
{
    float3 gamma = min(brightening.x * pow(toGamma(albedo), brightening.y), float3(1.0));
    float share = 0.8 * smoothstep(0.4, 1.0, 0.55 * (gamma.r + gamma.g + gamma.b));
    return toLinear(gamma * (0.37 + 0.8333333 * mix(noise, 0.37, share)));
}
// Instanced: matrices come from the per-instance transform
// array, bound at the draw group's base offset — instance_id starts at 0
// per draw call, so it indexes straight into the group's visible instances.
// Shared by the opaque and alpha-test pipeline variants (the function
// constant only specializes the fragment side).
vertex StaticVertexOut staticMeshVertex(
    StaticVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]])
{
    StaticVertexOut out;
    const device InstanceTransform &instance = instances[instanceID];
    float3 origin = instance.modelMatrix[3].xyz;
    float3 leaf = treeWindOffset(in.position, in.normal, in.color.a, origin, draw, frame);
    float4 world = instance.modelMatrix * float4(in.position + leaf, 1.0);
    BillboardTurn turn = billboardTurn(draw, instance.modelMatrix, frame);
    world.xyz = turn.pivot + turn.rotation * (world.xyz - turn.pivot);
    out.position = frame.viewProjectionMatrix * world;
    out.normal = turn.rotation * (instance.normalMatrix * float4(in.normal, 0.0)).xyz;
    out.worldPosition = world.xyz;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    out.color = float4(in.color.rgb, draw.windMotion.w > 0.0 ? 1.0 : in.color.a);
    out.instanceColor = instance.instanceColor;
    out.fadeOut = instance.grassParameters.w;
    out.dimmed = instance.grassParameters.z;
    out.holes = instance.grassParameters.xy;
    out.highlight = 1.0 - instance.surfaceFade.x;
    setBasis(out, turn.rotation * upper3x3(instance.normalMatrix));
    return out;
}

// Bind-pose hardware skinning. Bone matrices use Gamebryo's documented
// rootParentToSkin * currentBoneToRootParent * skinToBoneBind composition;
// animation will replace this immutable per-mesh buffer in milestone 6.
vertex StaticVertexOut skinnedMeshVertex(
    SkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]],
    const device float4 *bonePivots [[buffer(BufferIndexBonePivots)]])
{
    const device InstanceTransform &instance = instances[instanceID];
    uint moving = treeMovingBones(
        draw.treeBoneAmplitude, draw.treeBoneShare, instance.modelMatrix, frame.cameraPosition);
    float4 skinPosition = 0.0;
    float3 skinNormal = 0.0;
    float3x3 skinBasis = float3x3(0.0);
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        uint index = in.boneIndices[influence];
        matrix_float4x4 bone = bones[index];
        float4 bonePosition = bone * float4(in.position, 1.0);
        float3 boneNormal = (bone * float4(in.normal, 0.0)).xyz;
        float3x3 boneBasis = upper3x3(bone);
        if (moving > 0 && weight > 0.0) {
            float3 moved = bonePosition.xyz;
            float3x3 turn = treeBoneChain(
                index, moved, bonePivots, moving, instance.modelMatrix, draw.treeBoneAmplitude,
                draw.treeBoneFrequency, frame.treeWind.z);
            bonePosition.xyz = moved;
            boneNormal = turn * boneNormal;
            boneBasis = turn * boneBasis;
        }
        skinPosition += weight * bonePosition;
        skinNormal += weight * boneNormal;
        skinBasis = skinBasis + boneBasis * weight;
    }
    skinPosition.xyz += treeWindOffset(
        in.position, in.normal, in.color.a, instance.modelMatrix[3].xyz, draw, frame);
    float4 world = instance.modelMatrix * skinPosition;
    StaticVertexOut out;
    out.position = frame.viewProjectionMatrix * world;
    out.normal = (instance.normalMatrix * float4(skinNormal, 0.0)).xyz;
    out.worldPosition = world.xyz;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    out.color = float4(in.color.rgb, draw.windMotion.w > 0.0 ? 1.0 : in.color.a);
    out.instanceColor = instance.instanceColor;
    out.fadeOut = instance.grassParameters.w;
    out.dimmed = instance.grassParameters.z;
    out.holes = instance.grassParameters.xy;
    out.highlight = 1.0 - instance.surfaceFade.x;
    setBasis(out, upper3x3(instance.normalMatrix) * skinBasis);
    return out;
}

vertex StaticVertexOut morphedSkinnedMeshVertex(
    MorphedSkinnedVertexIn in [[stage_in]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device InstanceTransform *instances [[buffer(BufferIndexInstanceTransforms)]],
    const device matrix_float4x4 *bones [[buffer(BufferIndexBoneMatrices)]])
{
    float4 skinPosition = 0.0;
    float3 skinNormal = 0.0;
    float3x3 skinBasis = float3x3(0.0);
    float3 position = in.position + in.morphPositionDelta;
    float3 normal = in.normal + in.morphNormalDelta;
    for (uint influence = 0; influence < 4; ++influence) {
        float weight = in.boneWeights[influence];
        matrix_float4x4 bone = bones[in.boneIndices[influence]];
        skinPosition += weight * (bone * float4(position, 1.0));
        skinNormal += weight * (bone * float4(normal, 0.0)).xyz;
        skinBasis = skinBasis + upper3x3(bone) * weight;
    }
    const device InstanceTransform &instance = instances[instanceID];
    float4 world = instance.modelMatrix * skinPosition;
    StaticVertexOut out;
    out.position = frame.viewProjectionMatrix * world;
    out.normal = (instance.normalMatrix * float4(skinNormal, 0.0)).xyz;
    out.worldPosition = world.xyz;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    out.color = in.color;
    out.instanceColor = instance.instanceColor;
    out.fadeOut = instance.grassParameters.w;
    out.dimmed = instance.grassParameters.z;
    out.holes = instance.grassParameters.xy;
    out.highlight = 1.0 - instance.surfaceFade.x;
    setBasis(out, upper3x3(instance.normalMatrix) * skinBasis);
    return out;
}

struct SurfaceMaps
{
    texture2d<float> normal;
    texture2d<float> glow;
    texture2d<float> detail;
    texturecube<float> environment;
    texture2d<float> environmentMask;
    texture2d<float> layer;
    texture2d<float> backLight;
};

// The surface normal and the specular and reflection mask from the normal map.
struct SurfaceNormal
{
    float3 world;
    float3 tangentSpace;
    float mask;
};

static SurfaceNormal surfaceNormal(
    StaticVertexOut in, float3x3 frame, float2 uv, uint terms, SurfaceMaps maps, sampler trilinear)
{
    SurfaceNormal result = {frame[2], float3(0, 0, 1), 1.0};
    if (!hasTerm(terms, ShadingTermNormalMap)) {
        return result;
    }
    float4 texel = maps.normal.sample(trilinear, uv);
    result.mask = texel.a;
    if (hasTerm(terms, ShadingTermModelSpaceNormals)) {
        // Model-space maps store x, z, y in r, g, b (NifSkope sk_msn, confirmed on
        // the real head maps). The basis carries them to world space.
        float3x3 basis = float3x3(in.basisX, in.basisY, in.basisZ);
        result.world = normalize(basis * (texel.rbg * 2.0 - 1.0));
        return result;
    }
    result.tangentSpace = normalize(texel.rgb * 2.0 - 1.0);
    result.world = normalize(frame * result.tangentSpace);
    return result;
}

// An overlay is lit with the base normal map, its x and y scaled by the dampener.
static SurfaceNormal
dampenedNormal(SurfaceNormal normal, float3x3 tangentFrame, float dampener, uint terms)
{
    if (!hasTerm(terms, ShadingTermNormalMap) || hasTerm(terms, ShadingTermModelSpaceNormals)) {
        return normal;
    }
    float3 flattened = float3(normal.tangentSpace.xy * dampener, normal.tangentSpace.z);
    normal.tangentSpace = normalize(flattened);
    normal.world = normalize(tangentFrame * normal.tangentSpace);
    return normal;
}

// The diffuse of a face or of skin with its tint; other shapes keep the diffuse
// (docs/skyrim/rendering/surface-shading.md#faces-skin-and-hair).
static float3 tintedDiffuse(
    float3 diffuse,
    float2 uv,
    uint terms,
    constant DrawUniforms &draw,
    SurfaceMaps maps,
    sampler trilinear)
{
    if (hasTerm(terms, ShadingTermSkinTint)) {
        float3 blend = softBlend(storedValue(diffuse), draw.tintColor.rgb);
        return sampledValue(blend * float3(259.0, 255.0, 259.0) / 256.0);
    }
    if (!hasTerm(terms, ShadingTermFaceTint)) {
        return diffuse;
    }
    float3 tint = storedValue(maps.layer.sample(trilinear, uv).rgb);
    float3 detail = 64.0 / 255.0;
    if (hasTerm(terms, ShadingTermFaceDetail)) {
        detail = storedValue(maps.detail.sample(trilinear, uv).rgb);
    }
    float3 factor = (detail + float3(1.0, 0.0, 1.0) / 255.0) * 255.0 / 64.0;
    return sampledValue(softBlend(storedValue(diffuse), tint) * factor);
}

static float3 reflection(
    float3 normal,
    float3 toEye,
    float mask,
    float2 uv,
    uint terms,
    constant DrawUniforms &draw,
    SurfaceMaps maps,
    sampler trilinear)
{
    if (!hasTerm(terms, ShadingTermEnvironment)) {
        return 0.0;
    }
    float3 cube = maps.environment.sample(trilinear, cubeDirection(reflect(-toEye, normal))).rgb;
    if (hasTerm(terms, ShadingTermEnvironmentMask)) {
        mask = maps.environmentMask.sample(trilinear, uv).r;
    }
    return cube * draw.lightingEffects.z * mask;
}

struct LitInput
{
    float3 albedo;
    float3 toEye;
    /// +u, and the hair factor or 0, for the anisotropic highlight.
    float3 tangent;
    float3 lobeTint;
    float2 uv;
    float shadow;
    uint terms;
    PointShadows pointShadows;
    /// Snow cover from a snow mesh or directional material, 0 to 1.
    float snowMask;
};

// The emissive colour, or the reference's emittance on an external-emittance shape.
static float3 emittedLight(
    StaticVertexOut in,
    LitInput input,
    constant DrawUniforms &draw,
    SurfaceMaps maps,
    sampler trilinear)
{
    uint terms = input.terms;
    bool external = hasTerm(terms, ShadingTermExternalEmittance) && in.instanceColor.a > 0.0;
    if (!hasTerm(terms, ShadingTermEmissive) && !external) {
        return 0.0;
    }
    float3 emitted = (external ? in.instanceColor.rgb : draw.emissive.rgb) * draw.emissive.a;
    if (hasTerm(terms, ShadingTermGlowMap)) {
        emitted *= maps.glow.sample(trilinear, input.uv).rgb;
    }
    return emitted;
}

// `snowSpecular` gets the point lights' specular, which the snow sheen takes.
static float3 litSurface(
    StaticVertexOut in,
    LitInput input,
    SurfaceNormal normal,
    constant FrameUniforms &frame,
    constant DrawUniforms &draw,
    const device PointLightUniform *pointLights,
    SurfaceMaps maps,
    sampler trilinear,
    thread float3 &snowSpecular)
{
    uint terms = input.terms;
    float3 softened = normal.world;
    float3 shifted = normal.world;
    if (hasTerm(terms, ShadingTermAnisotropicLighting)) {
        softened = normalize(0.5 * normal.world + normalize(in.normal));
        shifted = normalize(softened - 0.05 * input.tangent);
    }
    LightGeometry geometry = {
        normal.world,
        input.toEye,
        softened,
        shifted,
        input.lobeTint,
        max(draw.specular.a, 1.0),
        draw.lightingEffects.x,
        draw.lightingEffects.y};
    LightSums sums = {0.0, 0.0, 0.0, 0.0, 0.0};
    addLight(sums, geometry, -frame.sunDirection, frame.sunColor * input.shadow, terms);
    float3 sunSpecular = sums.specular;
    addPointLights(
        sums, geometry, in.worldPosition, pointLights, draw.pointLightCount, terms,
        input.pointShadows);
    if (!plainSurface && draw.layerCategory == RenderLayerBitActors) {
        sums.diffuse += characterLight(normal.world, input.toEye, frame);
    }
    float3 ambient = directionalAmbient(normal.world, frame) + baseAmbient(frame);
    float3 emitted = emittedLight(in, input, draw, maps, trilinear);
    float3 masked = 0.0;
    if (hasTerm(terms, ShadingTermRimLighting) || hasTerm(terms, ShadingTermSoftLighting)) {
        masked = (sums.rim + sums.soft) * maps.glow.sample(trilinear, input.uv).rgb;
    }
    float3 back = 0.0;
    if (hasTerm(terms, ShadingTermBackLighting)) {
        back = sums.back * maps.backLight.sample(trilinear, input.uv).rgb;
    }
    float3 illumination = sums.diffuse + ambient + emitted + back + masked;
    float3 specular = 0.0;
    if (hasTerm(terms, ShadingTermSpecular)) {
        float mask = normal.mask;
        if (hasTerm(terms, ShadingTermSpecularMap)) {
            mask = maps.backLight.sample(trilinear, input.uv).r;
        }
        specular = draw.specular.rgb * mask * sums.specular;
        specular *= 1.0 - input.snowMask;
        snowSpecular = sums.specular - sunSpecular;
    }
    if (hasTerm(terms, ShadingTermSparkle)) {
        SparkleInput sparkleInput = {input.uv, normal.world, draw.multiLayer, normal.mask};
        specular += sparkleLight(
            sparkleInput, frame.sunColor * input.shadow * (1.0 - input.snowMask),
            -frame.sunDirection, maps.detail, trilinear);
        for (uint index = 0; index < draw.pointLightCount; ++index) {
            PointLightUniform light = pointLights[index];
            float3 toLight = light.positionRadius.xyz - in.worldPosition;
            float reach = saturate(length(toLight) / max(light.positionRadius.w, 0.0001));
            float3 colour = light.colorFalloff.rgb * (1.0 - reach * reach) *
                            pointShadowAt(input.pointShadows, index) * (1.0 - input.snowMask);
            specular +=
                sparkleLight(sparkleInput, colour, normalize(toLight), maps.detail, trilinear);
        }
    }
    snowSpecular *= in.highlight;
    return toLinear(toGamma(input.albedo) * illumination + specular * in.highlight);
}

// Additive pipelines add the colour as it is, so the shader applies the source factor.
// Opaque: alpha only gates the test, as the premultiplied frame shows a lower one as white.
static inline float4 blendOutput(
    float3 colour,
    float alpha,
    float3 worldPosition,
    constant FrameUniforms &frame,
    constant DrawUniforms &draw)
{
    if (!solidSurface && draw.additiveBlend != 0) {
        bool plainFog = (draw.effectFlags & EffectFlagPlainFog) != 0;
        float3 added = plainFog ? applyBlendedFog(colour, worldPosition, frame)
                                : applyAdditiveFog(colour, worldPosition, frame);
        return float4(draw.additiveBlend == 1 ? added * alpha : added, alpha);
    }
    if (alphaBlendEnabled) {
        return float4(applyBlendedFog(colour, worldPosition, frame), alpha);
    }
    return float4(applyFog(colour, worldPosition, frame), 1.0);
}

// Drops a screen-door pixel after its quad's texture reads; mixes a blended pixel.
static inline float4 shownPixel(float4 colour, bool hidden, float4 behind, uint additiveBlend)
{
    if (!solidSurface && hidden) {
        discard_fragment();
    }
    return alphaBlendEnabled && additiveBlend == 0 ? gammaBlend(colour, behind) : colour;
}

fragment float4 staticMeshFragment(
    StaticVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant DrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device PointLightUniform *pointLights [[buffer(BufferIndexPointLights)]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]],
    texture2d<float> effectPalette [[texture(TextureIndexEffectPalette)]],
    texture2d<float> normalMap [[texture(TextureIndexSurfaceNormal)]],
    texture2d<float> glowMap [[texture(TextureIndexSurfaceGlow)]],
    texture2d<float> detailMap [[texture(TextureIndexSurfaceDetail)]],
    texturecube<float> environmentMap [[texture(TextureIndexSurfaceEnvironment)]],
    texture2d<float> environmentMask [[texture(TextureIndexSurfaceEnvironmentMask)]],
    texture2d<float> layerMap [[texture(TextureIndexSurfaceLayer)]],
    texture2d<float> backLightMap [[texture(TextureIndexSurfaceBackLight)]],
    texture2d<float> projectedDiffuse [[texture(TextureIndexProjectedDiffuse)]],
    texture2d<float> projectedNoise [[texture(TextureIndexProjectedNoise)]],
    texture2d<float> sceneColour [[texture(TextureIndexSceneColor)]],
    array<texture2d<float>, 4> holesMaps [[texture(TextureIndexMembraneHoles)]],
    depth2d_array<float> shadowMap [[texture(TextureIndexShadowMap)]],
    depth2d_array<float> auxiliary [[texture(TextureIndexAuxiliaryShadowMap)]],
    depth2d_array<float> pointShadowMap [[texture(TextureIndexPointShadowMap)]],
    depth2d<float> sceneDepth [[texture(TextureIndexSceneDepth)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]],
    sampler shadowSampler [[sampler(SamplerIndexShadowCompare)]],
    raytracing::instance_acceleration_structure rayScene
    [[buffer(BufferIndexRayScene), function_constant(rayTracedShadows)]],
    float4 behind [[color(0), function_constant(alphaBlendValue)]])
{
    SurfaceMaps maps = {normalMap,       glowMap,  detailMap,   environmentMap,
                        environmentMask, layerMap, backLightMap};
    uint terms = draw.materialFlags & frame.shadingTerms;
    if (plainSurface) {
        terms &= uint(ShadingTermSetPlain);
    }
    float3 toEye = normalize(frame.cameraPosition - in.worldPosition);
    // Derivatives first: they need every pixel of the quad, before any discard.
    float3x3 tangentFrame = textureFrame(normalize(in.normal), in.worldPosition, in.texcoord);
    float3 toEyeTangent = toEye * tangentFrame;
    float2 uv = in.texcoord;
    if (hasTerm(terms, ShadingTermParallax)) {
        float height = detailMap.sample(trilinear, uv).r;
        // The game takes the view direction in the space of the model here.
        float3 toEyeModel =
            normalize(float3(dot(in.basisX, toEye), dot(in.basisY, toEye), dot(in.basisZ, toEye)));
        uv += toEyeModel.xy * (height * 0.08 - 0.04);
    }
    float4 diffuse = diffuseMap.sample(trilinear, uv);
    // The game samples a volume in this 2D slot as transparent black (docs/skyrim/formats/dds.md).
    if (!solidSurface && (draw.effectFlags & EffectFlagSourceVolume) != 0) {
        diffuse = float4(0.0);
    }
    bool isEffect = !solidSurface && (draw.effectFlags & EffectFlagEnabled) != 0;
    float4 effect = 0.0;
    float alpha = diffuse.a * in.color.a * draw.materialAlpha;
    if (isEffect) {
        float soft = effectSoftFade(
            draw.effectFlags, in.position.xy, in.worldPosition, draw.effectSoftDepth, frame,
            sceneDepth);
        effect = effectShade(
            diffuse, in.color, normalize(in.normal), toEye,
            EffectTerms{
                draw.effectFlags, draw.effectFalloff, draw.effectBaseColor,
                draw.effectBaseColorScale},
            effectPalette, soft * draw.materialAlpha);
        alpha = effect.a;
    }
    float opacity = 1.0 - saturate(in.dimmed);
    bool softDrop = isEffect && (draw.effectFlags & EffectFlagSoft) != 0 && alpha < 0.003;
    if (softDrop || (alphaTestEnabled && alpha * opacity < draw.alphaThreshold)) {
        discard_fragment();
    }
    // A membrane's holes texture dissolves its target where the green is below the
    // reference (docs/skyrim/formats/effect-shaders.md#how-the-game-draws-a-membrane).
    if (!solidSurface && in.holes.y > 0.5) {
        uint slot = min(uint(in.holes.y) - 1u, 3u);
        if (holesMaps[slot].sample(trilinear, in.texcoord).g < in.holes.x) {
            discard_fragment();
        }
    }
    // Screen-door pixels drop at the return: a discard here would break the derivatives
    // of the kept pixels in the same quad, and their textures would read the smallest mip.
    bool screenDoorHidden = false;
    if (!solidSurface && hasTerm(terms, ShadingTermScreenDoor)) {
        screenDoorHidden = alpha < screenDoorThreshold(in.position.xy);
        alpha = 1.0;
    }
    // A reference fading out, such as a dismissed summon, drops whole pixels.
    screenDoorHidden = screenDoorHidden ||
                       (in.fadeOut > 0.0 && 1.0 - in.fadeOut < screenDoorThreshold(in.position.xy));
    // An overlay directional material is a pass of its own: it keeps the shape's normal map
    // and reads every other map across its direction
    // (docs/skyrim/rendering/surface-shading.md#directional-materials).
    uint projected = plainSurface ? 0u : uint(draw.projectedParameters.w);
    bool overlayPass = !solidSurface && (projected & 3u) == 3u;
    ProjectedLayer layer = {float3(0.0), 0.0};
    SurfaceNormal normal = {tangentFrame[2], float3(0, 0, 1), 1.0};
    if (overlayPass) {
        normal = surfaceNormal(in, tangentFrame, uv, terms, maps, trilinear);
        layer = projectedLayer(
            in.worldPosition, normal.world, in.color.a, draw, projectedDiffuse, projectedNoise,
            trilinear);
        screenDoorHidden = screenDoorHidden || layer.blend == 0.0;
        normal = dampenedNormal(normal, tangentFrame, draw.projectedColor.x, terms);
        uv = overlayUV(in.worldPosition, draw);
        diffuse = float4(layer.albedo, diffuseMap.sample(trilinear, uv).a);
    }
    if (debugViewActive) {
        DebugSurface surface = {
            in.worldPosition, in.normal, in.texcoord,
            diffuseMap.calculate_unclamped_lod(trilinear, in.texcoord), draw.layerCategory};
        return shownPixel(
            debugViewColor(frame, surface), screenDoorHidden, behind, draw.additiveBlend);
    }
    if (!solidSurface && hasTerm(terms, ShadingTermRefraction)) {
        RefractionInput refraction = {in.position.xy, uv, alpha, terms};
        float3 refractedColour =
            refracted(refraction, frame, draw, normalMap, sceneColour, trilinear);
        return shownPixel(
            float4(refractedColour, 1.0), screenDoorHidden, behind, draw.additiveBlend);
    }
    if (isEffect) {
        EffectLightInput light = {draw.effectFlags,
                                  draw.effectLightingInfluence,
                                  in.worldPosition,
                                  normalize(in.normal),
                                  toEye,
                                  in.instanceColor};
        float3 lit = effect.rgb * effectLight(light, frame, pointLights, draw.pointLightCount) *
                     (draw.additiveBlend == 2 ? opacity : 1.0);
        if (alphaBlendEnabled && (draw.effectFlags & EffectFlagMultiply) != 0) {
            if (screenDoorHidden) {
                discard_fragment();
            }
            float3 factor =
                multiplyFactor(lit, alpha * opacity, draw.effectFlags, in.worldPosition, frame);
            return float4(toLinear(toGamma(behind.rgb) * toGamma(factor)), behind.a);
        }
        float4 effectColour = blendOutput(lit, alpha * opacity, in.worldPosition, frame, draw);
        return shownPixel(effectColour, screenDoorHidden, behind, draw.additiveBlend);
    }
    if (!overlayPass) {
        normal = surfaceNormal(in, tangentFrame, uv, terms, maps, trilinear);
    }
    float shadow =
        draw.receivesShadows != 0
            ? sunShadowFactor(in.worldPosition, frame, shadowMap, auxiliary, shadowSampler)
            : 1.0;
    if (rayTracedShadows) {
        float traced =
            draw.receivesShadows != 0
                ? rayTracedSunShadow(in.worldPosition, normalize(in.normal), frame, rayScene)
                : 1.0;
        if (rayShadowView) {
            return shownPixel(
                float4(float3(traced), 1.0), screenDoorHidden, behind, draw.additiveBlend);
        }
        shadow = min(shadow, traced);
    }
    float3 vertexColour = in.color.rgb;
    bool hair = hasTerm(terms, ShadingTermTintColor) && !hasTerm(terms, ShadingTermSkinTint);
    if (hair) {
        // Hair: green moves the texture towards the hair colour, and nothing else darkens it.
        vertexColour = 1.0 + in.color.g * (draw.tintColor.rgb - 1.0);
    }
    float3 lobeTint = hair ? vertexColour : 0.0;
    vertexColour = linearVertexColour(vertexColour, frame);
    float3 albedo = tintedDiffuse(diffuse.rgb, uv, terms, draw, maps, trilinear) * vertexColour;
    float snowMask = 0.0;
    if (projected != 0) {
        if ((projected & 3u) != 0 && !overlayPass) {
            layer = projectedLayer(
                in.worldPosition, normal.world, in.color.a, draw, projectedDiffuse, projectedNoise,
                trilinear);
            albedo = mix(albedo, layer.albedo, layer.blend);
        }
        snowMask = projectedSnowMask(projected, layer.blend, diffuse.a);
    }
    if (hasTerm(terms, ShadingTermLandscapeNoise)) {
        float noise = detailMap.sample(trilinear, uv * 3.0).r;
        albedo = landscapeNoiseAlbedo(albedo, noise, frame.terrainLODBrightening);
    }
    if (hasTerm(terms, ShadingTermMultiLayer)) {
        float innerAlpha = layerMap.sample(trilinear, uv).a;
        float2 inner =
            innerLayerCoordinate(uv, toEyeTangent, normal.tangentSpace, draw, innerAlpha);
        float3 innerColour = layerMap.sample(trilinear, inner).rgb * vertexColour;
        float outerMix = max(1.0 - max(dot(normal.world, toEye), 0.0), diffuse.a);
        albedo = mix(innerColour, albedo, outerMix);
    }
    float3 reflected =
        reflection(normal.world, toEye, normal.mask, uv, terms, draw, maps, trilinear);
    reflected *= hasTerm(terms, ShadingTermEnvironmentDistanceFade) ? in.highlight : 1.0;
    bool reflectionLit = hasTerm(terms, ShadingTermEnvironmentLightFade);
    albedo += reflectionLit ? reflected : 0.0;
    PointShadows pointShadows = pointShadowsAt(
        in.worldPosition, normalize(in.normal), frame.cameraPosition, pointLights,
        draw.pointLightCount, pointShadowMap, shadowSampler, draw.receivesShadows != 0);
    LitInput input = {albedo, toEye, tangentFrame[0], lobeTint, uv,
                      shadow, terms, pointShadows,    snowMask};
    float3 snowSpecular = 0.0;
    float3 lit =
        litSurface(in, input, normal, frame, draw, pointLights, maps, trilinear, snowSpecular);
    lit += reflectionLit ? 0.0 : reflected;
    bool opaque = solidSurface || (!alphaBlendEnabled && draw.additiveBlend == 0);
    bool packsSnow = opaque && draw.packsSnow != 0 && snowMask > 0.0;
    float sheen = 0.0;
    if (snowMask > 0.0 && frame.snowRim != 0) {
        sheen = snowSheen(snowRim(toEye, normalize(in.normal), normal.world), snowSpecular);
        lit = packsSnow ? lit : addSnowSheen(lit, sheen * snowMask);
    }
    float shown = alpha * opacity;
    float4 output = blendOutput(lit, shown, in.worldPosition, frame, draw);
    output.rgb = clampLitOutput(output.rgb, frame.litOutputScale);
    if (opaque) {
        float reflection = reflectionMask(terms, normal.mask, draw.specular.rgb * in.highlight);
        output.a = packsSnow ? packSnow(snowMask, sheen) : sceneAlpha(snowMask, reflection);
    }
    return shownPixel(output, screenDoorHidden, behind, draw.additiveBlend);
}
