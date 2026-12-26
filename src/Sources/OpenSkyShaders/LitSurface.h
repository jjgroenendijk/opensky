#ifndef LitSurface_h
#define LitSurface_h

// The maps, the normal, and the light sum of a lit mesh fragment
// (docs/opensky/rendering/surface-shading.md).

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

#endif
