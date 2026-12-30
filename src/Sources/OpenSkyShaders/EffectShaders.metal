#include "ShaderCommon.h"
#include "EffectShading.h"

// CPU particle path: six vertex_id corners per instance. Camera basis comes
// from FrameUniforms, so every quad remains billboarded without CPU rebuild.

typedef struct
{
    float4 position [[position]];
    float3 worldPosition;
    float2 texcoord;
    float4 color;
    /// The particle's own point, one for all its corners.
    float3 anchor [[flat]];
} ParticleVertexOut;

vertex ParticleVertexOut particleVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    const device ParticleInstance *particles [[buffer(BufferIndexParticleInstances)]])
{
    constexpr float2 corners[6] = {float2(-1, -1), float2(1, -1), float2(-1, 1),
                                   float2(-1, 1),  float2(1, -1), float2(1, 1)};
    const device ParticleInstance &particle = particles[instanceID];
    float2 corner = corners[vertexID];
    float2 turn = particle.rotation.xy;
    float2 turned =
        float2(corner.x * turn.x - corner.y * turn.y, corner.x * turn.y + corner.y * turn.x);
    float3 world =
        particle.positionSize.xyz +
        (frame.cameraRight * turned.x + frame.cameraUp * turned.y) * particle.positionSize.w;
    ParticleVertexOut out;
    out.position = frame.viewProjectionMatrix * float4(world, 1.0);
    out.worldPosition = world;
    float2 atlasUV = corner * 0.5 + 0.5;
    out.texcoord = particle.uvRect.xy + atlasUV * particle.uvRect.zw;
    out.color = particle.color;
    out.anchor = particle.positionSize.xyz;
    return out;
}

// A ribbon band (docs/opensky/rendering/particles.md#ribbons): positionSize and rotation hold the
// start and end point and width, uvRect.xy the coordinate along the band, uvRect.z the kind.
// 2 is a lightning piece (side in color.xyz, alphas in color.w and uvRect.w); 3 a rain streak in a
// texture cell (origin uvRect.xy, height uvRect.w, width rotation.w, grey color.y, and in color.x
// the drop's own place along the streak); 4 a point of a trail, which joins to the next instance
// unless uvRect.w is 1 (U in uvRect.x, side in rotation.xyz).
static float3 trailEdge(const device ParticleInstance &point, float across)
{
    return point.positionSize.xyz + point.rotation.xyz * (across * point.positionSize.w * 0.5);
}

static ParticleVertexOut trailVertex(
    const device ParticleInstance *points, uint index, float2 corner, constant FrameUniforms &frame)
{
    const device ParticleInstance &start = points[index];
    const device ParticleInstance &next = points[start.uvRect.w > 0.5 ? index : index + 1];
    float3 world = mix(trailEdge(start, corner.x), trailEdge(next, corner.x), corner.y);
    ParticleVertexOut out;
    out.position = frame.viewProjectionMatrix * float4(world, 1.0);
    out.worldPosition = world;
    out.texcoord = float2(mix(start.uvRect.x, next.uvRect.x, corner.y), corner.x * 0.5 + 0.5);
    out.color = mix(start.color, next.color, corner.y);
    out.anchor = start.positionSize.xyz;
    return out;
}

vertex ParticleVertexOut ribbonVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    const device ParticleInstance *particles [[buffer(BufferIndexParticleInstances)]])
{
    constexpr float2 corners[6] = {float2(-1, 0), float2(1, 0), float2(-1, 1),
                                   float2(-1, 1), float2(1, 0), float2(1, 1)};
    const device ParticleInstance &band = particles[instanceID];
    float2 corner = corners[vertexID];
    if (band.uvRect.z > 3.5) {
        return trailVertex(particles, instanceID, corner, frame);
    }
    float3 start = band.positionSize.xyz;
    float3 end = band.rotation.xyz;
    float3 point = mix(start, end, corner.y);
    float acrossUV = corner.x * 0.5 + 0.5;
    float3 side;
    float width;
    ParticleVertexOut out;
    out.anchor = start;
    if (band.uvRect.z > 2.5) {
        out.anchor = mix(start, end, band.color.x);
        side = cross(end - start, frame.cameraPosition - point);
        float sideLength = length(side);
        side = sideLength > 1e-5 ? side / sideLength : frame.cameraRight;
        width = band.positionSize.w;
        out.texcoord =
            band.uvRect.xy + float2(acrossUV, corner.y) * float2(band.rotation.w, band.uvRect.w);
        out.color = float4(band.color.yyy, band.color.w);
    } else {
        side = band.color.xyz;
        width = mix(band.positionSize.w, band.rotation.w, corner.y);
        out.texcoord = float2(acrossUV, mix(band.uvRect.x, band.uvRect.y, corner.y));
        out.color = float4(1.0, 1.0, 1.0, mix(band.color.w, band.uvRect.w, corner.y));
    }
    float3 world = point + side * (corner.x * width * 0.5);
    out.position = frame.viewProjectionMatrix * float4(world, 1.0);
    out.worldPosition = world;
    return out;
}

// Rain occlusion: a drop behind the nearest surface along the fall is under a roof, and so
// is one outside the map (docs/skyrim/sky/precipitation.md#the-test).
static bool
precipitationOccluded(float3 world, constant FrameUniforms &frame, depth2d_array<float> auxiliary)
{
    if (frame.precipitationOcclusionEnabled == 0) {
        return false;
    }
    float4 view = frame.precipitationOcclusion * float4(world, 1.0);
    float2 uv = view.xy * float2(0.5, -0.5) + 0.5;
    if (any(uv < 0.0) || any(uv >= 1.0)) {
        return true;
    }
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    float roof = auxiliary.sample(
        nearest, uv * (float(ShadowConstantPrecipitationResolution) / ShadowConstantAuxiliarySize),
        ShadowConstantPrecipitationSlice);
    return view.z > roof;
}

// A particle shades like an effect shape that faces the eye: the particle colour is
// its vertex colour (docs/skyrim/rendering/particles.md).
#define PARTICLE_FRAGMENT_ARGUMENTS                                                                \
    ParticleVertexOut in [[stage_in]],                                                             \
        constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],                        \
        constant ParticleEffectUniforms &effect [[buffer(BufferIndexDrawUniforms)]],               \
        const device PointLightUniform *pointLights [[buffer(BufferIndexPointLights)]],            \
        texture2d<float> sourceMap [[texture(TextureIndexDiffuse)]],                               \
        texture2d<float> palette [[texture(TextureIndexEffectPalette)]],                           \
        depth2d<float> sceneDepth [[texture(TextureIndexSceneDepth)]],                             \
        depth2d_array<float> auxiliary [[texture(TextureIndexAuxiliaryShadowMap)]],                \
        sampler trilinear [[sampler(SamplerIndexTrilinear)]]

static float4 particleColor(
    ParticleVertexOut in,
    constant FrameUniforms &frame,
    constant ParticleEffectUniforms &effect,
    const device PointLightUniform *pointLights,
    texture2d<float> sourceMap,
    texture2d<float> palette,
    depth2d<float> sceneDepth,
    depth2d_array<float> auxiliary,
    sampler trilinear)
{
    if ((effect.flags & EffectFlagPrecipitation) != 0 &&
        precipitationOccluded(in.anchor, frame, auxiliary)) {
        discard_fragment();
    }
    float3 toEye = normalize(frame.cameraPosition - in.worldPosition);
    float soft = effectSoftFade(
        effect.flags, in.position.xy, in.worldPosition, effect.softDepth, frame, sceneDepth);
    // A particle has no vertex normal, so it takes no falloff.
    uint flags = effect.flags & ~uint(EffectFlagFalloff);
    float4 shaded = effectShade(
        sourceMap.sample(trilinear, in.texcoord), in.color, toEye, toEye,
        EffectTerms{flags, effect.falloff, effect.baseColor, effect.baseColorScale}, palette, soft);
    float alpha = shaded.a;
    if (alpha < 0.003) {
        discard_fragment();
    }
    EffectLightInput light = {effect.flags, effect.lighting.x, in.worldPosition, toEye,
                              toEye,        effect.emittance};
    float3 rgb = shaded.rgb * effectLight(light, frame, pointLights, effect.pointLightCount);
    if ((effect.flags & EffectFlagMultiply) != 0) {
        return float4(multiplyFactor(rgb, alpha, effect.flags, in.worldPosition, frame), alpha);
    }
    bool adds = effect.lighting.y > 0.5 && (effect.flags & EffectFlagPlainFog) == 0;
    return float4(effectOutput(rgb, blendedFogAt(in.worldPosition, frame).y, adds, frame), alpha);
}

fragment float4 particleFragment(PARTICLE_FRAGMENT_ARGUMENTS)
{
    return particleColor(
        in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear);
}

// MetalFX's reactive mask: a particle moves without a motion vector of its own, so the
// share of the pixel it covers tells the scaler to trust this frame over its history. An
// additive particle covers by its brightness, as a dark corner of its card adds nothing.
fragment float4 particleReactiveFragment(PARTICLE_FRAGMENT_ARGUMENTS)
{
    float4 colour = particleColor(
        in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear);
    bool adds = effect.lighting.y > 0.5;
    float cover = adds ? saturate(max(colour.r, max(colour.g, colour.b))) * colour.a : colour.a;
    return float4(cover);
}

// Water and the blended surfaces animate without motion vectors. The stencil test keeps
// only their pixels, which take this frame alone, as the game's TAA does inside its water mask.
fragment float4 heldOutReactiveFragment()
{
    return float4(1.0);
}

// The alpha mode mixes stored gamma-space values, as the game does
// (docs/skyrim/rendering/image-space.md#blending). A float target keeps each thin card's step.
fragment float4 particleFragmentGammaMix(PARTICLE_FRAGMENT_ARGUMENTS, float4 behind [[color(0)]])
{
    return gammaBlend(
        particleColor(
            in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear),
        behind);
}

// `SRC_ALPHA, ONE`: the stored value times its alpha joins the stored value behind it.
fragment float4 particleFragmentGammaAdd(PARTICLE_FRAGMENT_ARGUMENTS, float4 behind [[color(0)]])
{
    float4 source = particleColor(
        in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear);
    return float4(
        gammaAdd(source.rgb, source.a, behind.rgb), source.a + behind.a * (1.0 - source.a));
}

// `ONE, ONE` of an effect shader record: the alpha does not weigh the colour.
fragment float4 particleFragmentGammaAddOne(PARTICLE_FRAGMENT_ARGUMENTS, float4 behind [[color(0)]])
{
    float4 source = particleColor(
        in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear);
    return float4(gammaAdd(source.rgb, 1.0, behind.rgb), source.a + behind.a * (1.0 - source.a));
}

// An 8-bit target would round a step smaller than one level away, so the mix adds up to
// half a level of noise before the store: on average the thin cards still add up.
fragment float4
particleFragmentGammaMixDithered(PARTICLE_FRAGMENT_ARGUMENTS, float4 behind [[color(0)]])
{
    float4 source = particleColor(
        in, frame, effect, pointLights, sourceMap, palette, sceneDepth, auxiliary, trilinear);
    float3 mixed = mix(toGamma(behind.rgb), toGamma(source.rgb), source.a);
    float2 seed = in.position.xy + frame.animationTime * 60.0;
    float noise = fract(52.9829189 * fract(dot(seed, float2(0.06711056, 0.00583715))));
    mixed = max(mixed + (noise - 0.5) / 255.0, 0.0);
    return float4(toLinear(mixed), source.a + behind.a * (1.0 - source.a));
}

// Decals (docs/skyrim/rendering/decals.md): a flat quad on the struck surface, lit by the
// sun and ambient with the surface normal, drawn after the opaque scene with a depth
// bias so it wins the depth test against the surface under it.

typedef struct
{
    float4 position [[position]];
    float3 worldPosition;
    float3 normal;
    float2 texcoord;
    float4 color;
} DecalVertexOut;

vertex DecalVertexOut decalVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    const device DecalInstance *decals [[buffer(BufferIndexParticleInstances)]])
{
    constexpr float2 corners[6] = {float2(-1, -1), float2(1, -1), float2(-1, 1),
                                   float2(-1, 1),  float2(1, -1), float2(1, 1)};
    const device DecalInstance &decal = decals[instanceID];
    float2 corner = corners[vertexID];
    float3 world = decal.center.xyz + decal.axisU.xyz * corner.x + decal.axisV.xyz * corner.y;
    DecalVertexOut out;
    out.position = frame.viewProjectionMatrix * float4(world, 1.0);
    out.worldPosition = world;
    out.normal = cross(decal.axisU.xyz, decal.axisV.xyz);
    out.texcoord =
        decal.uvRect.xy + float2(corner.x * 0.5 + 0.5, 0.5 - corner.y * 0.5) * decal.uvRect.zw;
    out.color = decal.color;
    return out;
}

// The decal colour's fourth value (DecalLook.shaderMode): 1 blends by the texture's alpha,
// 2 keeps only alpha above 128, 4 lights it, and the value / 8 is the specular exponent.
// Without a normal map a decal is unlit.
static float4 decalDiffuse(float4 texel, float4 color)
{
    uint mode = uint(color.a + 0.5) & 7u;
    if ((mode & 2u) != 0u && texel.a <= 128.0 / 255.0) {
        discard_fragment();
    }
    if ((mode & 1u) != 0u && texel.a <= 0.002) {
        discard_fragment();
    }
    return float4(texel.rgb * color.rgb, (mode & 1u) != 0u ? texel.a : 1.0);
}

static bool decalIsLit(float4 color)
{
    return (uint(color.a + 0.5) & 4u) != 0u;
}

static float4 litDecal(
    float4 diffuse,
    float4 color,
    float3 normal,
    float3 world,
    constant FrameUniforms &frame,
    depth2d_array<float> shadowMap,
    depth2d_array<float> auxiliary,
    sampler shadowSampler)
{
    float lambert = saturate(dot(normal, -frame.sunDirection));
    float shadow = sunShadowFactor(world, 0, frame, shadowMap, auxiliary, shadowSampler);
    float3 illumination =
        frame.sunColor * lambert * shadow + baseAmbient(frame) + directionalAmbient(normal, frame);
    float3 lit = diffuse.rgb * toLinear(illumination);
    float exponent = floor((color.a + 0.5) / 8.0);
    if (exponent > 0.0 && lambert > 0.0) {
        float3 toEye = normalize(frame.cameraPosition - world);
        float3 halfway = normalize(toEye - frame.sunDirection);
        float highlight = pow(saturate(dot(normal, halfway)), exponent) * shadow;
        lit += toLinear(frame.sunColor) * highlight;
    }
    return float4(applyFog(lit, world, frame), diffuse.a);
}

fragment float4 decalFragment(
    DecalVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]],
    depth2d_array<float> shadowMap [[texture(TextureIndexShadowMap)]],
    depth2d_array<float> auxiliary [[texture(TextureIndexAuxiliaryShadowMap)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]],
    sampler shadowSampler [[sampler(SamplerIndexShadowCompare)]])
{
    float4 diffuse = decalDiffuse(diffuseMap.sample(trilinear, in.texcoord), in.color);
    if (!decalIsLit(in.color)) {
        return float4(applyFog(diffuse.rgb, in.worldPosition, frame), diffuse.a);
    }
    return litDecal(
        diffuse, in.color, normalize(in.normal), in.worldPosition, frame, shadowMap, auxiliary,
        shadowSampler);
}

// Projected decal: a box around the decal. Each pixel the box covers reads the scene
// depth, rebuilds the surface point there, and draws when that point is inside the
// box, so the mark wraps around a curved body.

typedef struct
{
    float4 position [[position]];
    float3 worldPosition;
    /// Outward normal of the box face, to keep only the far faces.
    float3 faceNormal [[flat]];
    uint decal [[flat]];
} ProjectedDecalVertexOut;

static float3 projectedDecalDepthAxis(const device DecalInstance &decal)
{
    return normalize(cross(decal.axisU.xyz, decal.axisV.xyz)) * decal.center.w;
}

vertex ProjectedDecalVertexOut projectedDecalVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    const device DecalInstance *decals [[buffer(BufferIndexParticleInstances)]])
{
    constexpr float2 corners[6] = {float2(-1, -1), float2(1, -1), float2(-1, 1),
                                   float2(-1, 1),  float2(1, -1), float2(1, 1)};
    uint face = vertexID / 6;
    uint axis = face / 2;
    float side = (face & 1) != 0 ? 1.0 : -1.0;
    float2 corner = corners[vertexID % 6];
    float3 local = axis == 0   ? float3(side, corner.x, corner.y)
                   : axis == 1 ? float3(corner.x, side, corner.y)
                               : float3(corner.x, corner.y, side);
    const device DecalInstance &decal = decals[instanceID];
    float3 depthAxis = projectedDecalDepthAxis(decal);
    float3 world = decal.center.xyz + decal.axisU.xyz * local.x + decal.axisV.xyz * local.y +
                   depthAxis * local.z;
    float3 axes[3] = {decal.axisU.xyz, decal.axisV.xyz, depthAxis};
    ProjectedDecalVertexOut out;
    out.position = frame.viewProjectionMatrix * float4(world, 1.0);
    out.worldPosition = world;
    out.faceNormal = axes[axis] * side;
    out.decal = instanceID;
    return out;
}

// Moves a decal's 0-1 texture point by its height map (DecalInstance.surface w): plain
// parallax as lit meshes do it, or parallax occlusion in the DODT number of passes.
// toEye is in the decal's frame: x along U, y against V, z out of the surface.
static float2 decalParallax(
    float2 point,
    float3 toEye,
    float4 surface,
    float4 uvRect,
    texture2d<float> heightMap,
    sampler trilinear)
{
    uint mode = uint(surface.w + 0.5);
    if (mode == 0u) {
        return point;
    }
    if (mode == 1u) {
        float height = heightMap.sample(trilinear, uvRect.xy + point * uvRect.zw).r;
        return point + toEye.xy * (height * 0.08 - 0.04);
    }
    float layers = clamp(surface.z, 1.0, 64.0);
    float2 step = toEye.xy / max(toEye.z, 0.05) * (surface.y * 0.04) / layers;
    float reached = 0.0;
    float deep = 1.0 - heightMap.sample(trilinear, uvRect.xy + point * uvRect.zw, level(0)).r;
    for (float layer = 0.0; layer < layers && reached < deep; layer += 1.0) {
        point -= step;
        deep = 1.0 - heightMap.sample(trilinear, uvRect.xy + point * uvRect.zw, level(0)).r;
        reached += 1.0 / layers;
    }
    return point;
}

fragment float4 projectedDecalFragment(
    ProjectedDecalVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    const device DecalInstance *decals [[buffer(BufferIndexParticleInstances)]],
    texture2d<float> diffuseMap [[texture(TextureIndexDiffuse)]],
    texture2d<float> heightMap [[texture(TextureIndexDecalHeight)]],
    depth2d<float> sceneDepth [[texture(TextureIndexSceneDepth)]],
    depth2d_array<float> shadowMap [[texture(TextureIndexShadowMap)]],
    depth2d_array<float> auxiliary [[texture(TextureIndexAuxiliaryShadowMap)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]],
    sampler shadowSampler [[sampler(SamplerIndexShadowCompare)]])
{
    float3 toBox = in.worldPosition - frame.cameraPosition;
    float own = dot(toBox, frame.cameraForward);
    float4 unproject = frame.sceneDepthUnproject;
    float stored = sceneDepth.read(uint2(in.position.xy));
    float behind = unproject.y / (stored + unproject.x);
    float3 surface = frame.cameraPosition + toBox * (behind / own);
    // Derivatives first: they need every pixel of the quad, before any discard.
    float3 surfaceNormal = normalize(cross(dfdx(surface), dfdy(surface)));
    // Only the far faces draw, so each pixel blends once, also with the camera inside.
    if (dot(in.faceNormal, toBox) < 0.0 || unproject.z < 0.5 || own <= 0.0) {
        discard_fragment();
    }
    const device DecalInstance &decal = decals[in.decal];
    float3 depthAxis = projectedDecalDepthAxis(decal);
    float3 offset = surface - decal.center.xyz;
    float3 local = float3(
        dot(offset, decal.axisU.xyz) / length_squared(decal.axisU.xyz),
        dot(offset, decal.axisV.xyz) / length_squared(decal.axisV.xyz),
        dot(offset, depthAxis) / length_squared(depthAxis));
    if (any(abs(local) > 1.0)) {
        discard_fragment();
    }
    // A world decal keeps only the surface facing its axis more closely than the shared
    // angle, and fades out toward that angle (DecalRuntime.angleFade).
    float3 axis = normalize(depthAxis);
    float fade = 1.0;
    float threshold = decal.surface.x;
    if (threshold > -1.5) {
        float3 toEye = frame.cameraPosition - surface;
        float facing = abs(dot(surfaceNormal, axis)) * sign(dot(toEye, axis));
        if (facing <= threshold || threshold >= 1.0) {
            discard_fragment();
        }
        fade = (facing - threshold) / (1.0 - threshold);
    }
    float3 toEye = normalize(frame.cameraPosition - surface);
    float3 toEyeDecal = float3(
        dot(toEye, normalize(decal.axisU.xyz)), -dot(toEye, normalize(decal.axisV.xyz)),
        dot(toEye, axis));
    float2 point = decalParallax(
        float2(local.x * 0.5 + 0.5, 0.5 - local.y * 0.5), toEyeDecal, decal.surface, decal.uvRect,
        heightMap, trilinear);
    float2 texcoord = decal.uvRect.xy + point * decal.uvRect.zw;
    float4 diffuse = decalDiffuse(diffuseMap.sample(trilinear, texcoord), decal.color);
    diffuse.a *= fade;
    if (!decalIsLit(decal.color)) {
        return float4(applyFog(diffuse.rgb, surface, frame), diffuse.a);
    }
    return litDecal(
        diffuse, decal.color, normalize(depthAxis), surface, frame, shadowMap, auxiliary,
        shadowSampler);
}

// Effect-shader membrane over the target's meshes (docs/skyrim/formats/effect-shaders.md, "How the
// game draws a membrane"). The fill texture scrolls over the mesh UV; the edge term rises at
// grazing angles. The stored colour, already weighted by its alpha, adds to the frame.
fragment float4 membraneFragment(
    StaticVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant MembraneUniforms &membrane [[buffer(BufferIndexMembraneUniforms)]],
    texture2d<float> fillMap [[texture(TextureIndexMembraneFill)]],
    texture2d<float> palette [[texture(TextureIndexMembranePalette)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]],
    float4 behind [[color(0)]])
{
    float3 toEye = normalize(frame.cameraPosition - in.worldPosition);
    float facing = saturate(abs(dot(normalize(in.normal), toEye)));
    float edge = pow(1.0 - facing, max(membrane.edge.a, 0.05));
    uint flags = membrane.flags;
    float4 texel = (flags & MembraneFlagFillTexture) != 0u
                       ? fillMap.sample(trilinear, in.texcoord * membrane.uv.xy + membrane.uv.zw)
                       : float4(0.0, 0.0, 0.0, 1.0);
    texel.rgb = storedTexel(texel.rgb);
    float3 fillColour = storedTexel(membrane.fill.rgb);
    float fillAlpha = membrane.fill.a;
    float edgeAlpha = membrane.params.x;
    float scale = membrane.params.w;
    float3 color;
    float alpha;
    if ((flags & (MembraneFlagPaletteColor | MembraneFlagPaletteAlpha)) != 0u) {
        float base = fillAlpha + edge * edgeAlpha;
        alpha = (flags & MembraneFlagPaletteAlpha) != 0u
                    ? palette.sample(trilinear, float2(texel.a, base)).a
                    : base;
        float3 tint =
            (flags & MembraneFlagPaletteColor) != 0u
                ? storedTexel(palette.sample(trilinear, float2(texel.g, membrane.params.z)).rgb)
                : (texel.rgb + fillColour);
        color = tint * scale * alpha;
    } else {
        float fill = texel.a * fillAlpha;
        color = (texel.rgb + fillColour) * scale * fill +
                edge * edge * edgeAlpha * storedTexel(membrane.edge.rgb);
        alpha = fill + edge * edgeAlpha;
    }
    if (alpha < membrane.params.y) {
        discard_fragment();
    }
    return float4(gammaAdd(toLinear(color * frame.litOutputScale), 1.0, behind.rgb), behind.a);
}
