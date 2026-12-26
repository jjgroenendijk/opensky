#include "ShaderCommon.h"
#include "DebugView.h"
#include "LandSpecular.h"
#include "SnowShading.h"

// Terrain splat path (docs/opensky/rendering/scene-drawing.md): per-quadrant draw blends the BTXT
// base diffuse with up to TerrainConstantMaxLayers ATXT layer diffuses by
// per-vertex VTXT opacities (UESP LAND: VTXT holds a 0.0-1.0 opacity per
// painted vertex of the 17x17 quadrant grid). Weights arrive as a second
// vertex stream (TerrainVertexLayout, Rendering/RenderMesh.swift). Lighting
// matches staticMeshFragment so terrain shades like static meshes.

typedef struct
{
    float3 position [[attribute(VertexAttributePosition)]];
    float3 normal [[attribute(VertexAttributeNormal)]];
    float2 texcoord [[attribute(VertexAttributeTexcoord)]];
    float4 color [[attribute(VertexAttributeColor)]];
    float4 weights0 [[attribute(VertexAttributeLayerWeights0)]];
    float4 weights1 [[attribute(VertexAttributeLayerWeights1)]];
} TerrainVertexIn;

typedef struct
{
    float4 position [[position]];
    float3 normal;
    float3 worldPosition;
    float2 texcoord;
    float4 color;
    float4 weights0;
    float4 weights1;
    /// World direction of +u, east (TerrainMeshBuilder UVs). +v is north.
    float3 tangent;
} TerrainVertexOut;

vertex TerrainVertexOut terrainVertex(
    TerrainVertexIn in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant TerrainDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]])
{
    TerrainVertexOut out;
    float4 world = draw.modelMatrix * float4(in.position, 1.0);
    out.position = frame.viewProjectionMatrix * world;
    out.normal = (draw.normalMatrix * float4(in.normal, 0.0)).xyz;
    out.worldPosition = world.xyz;
    out.texcoord = in.texcoord * draw.uvScale + draw.uvOffset;
    out.color = in.color;
    out.weights0 = in.weights0;
    out.weights1 = in.weights1;
    out.tangent = (draw.modelMatrix * float4(1.0, 0.0, 0.0, 0.0)).xyz;
    return out;
}

/// Tangent-space normal from a TX01 texel. Z is rebuilt from XY, so a two-channel
/// map works too. Green points along +v (measured on the vanilla maps,
/// docs/skyrim/world/terrain.md).
static float2 terrainNormalXY(float4 texel)
{
    return texel.rg * 2.0 - 1.0;
}

/// Snow land reads a layer's normal map again at a quarter of the frequency and joins the
/// two by a reoriented normal blend where the layer's diffuse alpha is above 0.00001
/// (docs/skyrim/world/terrain.md#snow-ground).
static float2 snowLandNormalXY(texture2d<float> map, sampler trilinear, float2 uv, float alpha)
{
    float2 near = terrainNormalXY(map.sample(trilinear, uv));
    if (alpha <= 0.00001) {
        return near;
    }
    float2 far = terrainNormalXY(map.sample(trilinear, uv * 0.25));
    float3 base = float3(near, sqrt(saturate(1.0 - dot(near, near)))) + float3(0.0, 0.0, 1.0);
    float3 detail = float3(-far, sqrt(saturate(1.0 - dot(far, far))));
    return normalize(base * dot(base, detail) / base.z - detail).xy;
}

/// The blended layer normals bend the vertex normal. East is made orthogonal to it,
/// and north follows from the cross product. The game bends east on a slope: it uses
/// (x + 1) / 2 for its x (docs/skyrim/world/terrain.md#normal-maps).
static float3 terrainShadingNormal(TerrainVertexOut in, float2 blendedXY)
{
    float3 vertexNormal = normalize(in.normal);
    float3 tangent = normalize(in.tangent - vertexNormal * dot(in.tangent, vertexNormal));
    float3 bitangent = cross(vertexNormal, tangent);
    tangent.x = tangent.x * 0.5 + 0.5;
    float z = sqrt(saturate(1.0 - dot(blendedXY, blendedXY)));
    return normalize(tangent * blendedXY.x + bitangent * blendedXY.y + vertexNormal * z);
}

fragment float4 terrainFragment(
    TerrainVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant TerrainDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    const device PointLightUniform *pointLights [[buffer(BufferIndexPointLights)]],
    texture2d<float> baseMap [[texture(TextureIndexDiffuse)]],
    array<texture2d<float>, TerrainConstantMaxLayers> layerMaps
    [[texture(TextureIndexTerrainLayer0)]],
    texture2d<float> baseNormalMap [[texture(TextureIndexTerrainBaseNormal)]],
    array<texture2d<float>, TerrainConstantMaxLayers> layerNormalMaps
    [[texture(TextureIndexTerrainLayerNormal0)]],
    depth2d_array<float> shadowMap [[texture(TextureIndexShadowMap)]],
    depth2d_array<float> auxiliary [[texture(TextureIndexAuxiliaryShadowMap)]],
    depth2d_array<float> pointShadowMap [[texture(TextureIndexPointShadowMap)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]],
    sampler shadowSampler [[sampler(SamplerIndexShadowCompare)]],
    raytracing::instance_acceleration_structure rayScene
    [[buffer(BufferIndexRayScene), function_constant(rayTracedShadows)]])
{
    if (debugViewActive) {
        DebugSurface surface = {
            in.worldPosition, in.normal, in.texcoord,
            baseMap.calculate_unclamped_lod(trilinear, in.texcoord), uint(RenderLayerBitTerrain)};
        return debugViewColor(frame, surface);
    }
    // Start opaque base, then lerp each layer in over the running color in
    // ATXT layer order. Straight lerp by VTXT opacity is the plain reading of
    // the spec; the exact vanilla blend curve is UNCONFIRMED.
    float4 baseTexel = baseMap.sample(trilinear, in.texcoord);
    float3 albedo = baseTexel.rgb;
    float weights[TerrainConstantMaxLayers] = {in.weights0.x, in.weights0.y, in.weights0.z,
                                               in.weights0.w, in.weights1.x, in.weights1.y,
                                               in.weights1.z, in.weights1.w};
    bool normalMaps = draw.normalMapsEnabled != 0;
    bool snowLand = draw.snowLayers != 0;
    // The snow share sums weight x snow flag x diffuse alpha over the base and the layers.
    float snow = float((draw.snowLayers >> uint(TerrainConstantMaxLayers)) & 1u) * baseTexel.a;
    float2 normalXY = float2(0.0);
    // The specular mask is the normal maps' alpha and the power the LTEX SNAM values, both
    // blended by the layer weights.
    float powers[TerrainConstantMaxLayers] = {
        draw.layerSpecularPowers0.x, draw.layerSpecularPowers0.y, draw.layerSpecularPowers0.z,
        draw.layerSpecularPowers0.w, draw.layerSpecularPowers1.x, draw.layerSpecularPowers1.y,
        draw.layerSpecularPowers1.z, draw.layerSpecularPowers1.w};
    float specularPower = draw.baseSpecularPower;
    float specularMask = 0.0;
    if (normalMaps) {
        float4 baseNormal = baseNormalMap.sample(trilinear, in.texcoord);
        specularMask = baseNormal.a;
        normalXY = snowLand ? snowLandNormalXY(baseNormalMap, trilinear, in.texcoord, baseTexel.a)
                            : terrainNormalXY(baseNormal);
    }
    uint count = min(draw.layerCount, uint(TerrainConstantMaxLayers));
    for (uint layer = 0; layer < count; ++layer) {
        float weight = saturate(weights[layer]);
        float4 layerTexel = layerMaps[layer].sample(trilinear, in.texcoord);
        albedo = mix(albedo, layerTexel.rgb, weight);
        float flag = float((draw.snowLayers >> layer) & 1u);
        snow = mix(snow, flag * layerTexel.a, weight);
        specularPower = mix(specularPower, powers[layer], weight);
        if (normalMaps) {
            float4 layerNormal = layerNormalMaps[layer].sample(trilinear, in.texcoord);
            specularMask = mix(specularMask, layerNormal.a, weight);
            float2 layerXY =
                snowLand
                    ? snowLandNormalXY(layerNormalMaps[layer], trilinear, in.texcoord, layerTexel.a)
                    : terrainNormalXY(layerNormal);
            normalXY = mix(normalXY, layerXY, weight);
        }
    }
    float3 normal = normalMaps ? terrainShadingNormal(in, normalXY) : normalize(in.normal);
    float lambert = saturate(dot(normal, -frame.sunDirection));
    float shadow = sunShadowFactor(in.worldPosition, frame, shadowMap, auxiliary, shadowSampler);
    if (rayTracedShadows) {
        float traced = rayTracedSunShadow(in.worldPosition, normalize(in.normal), frame, rayScene);
        if (rayShadowView) {
            return float4(float3(traced), 1.0);
        }
        shadow = min(shadow, traced);
    }
    PointShadows pointShadows = pointShadowsAt(
        in.worldPosition, normalize(in.normal), frame.cameraPosition, pointLights,
        draw.pointLightCount, pointShadowMap, shadowSampler);
    float3 illumination =
        frame.sunColor * lambert * shadow + baseAmbient(frame) + directionalAmbient(normal, frame) +
        pointLighting(in.worldPosition, normal, pointLights, draw.pointLightCount, pointShadows);
    float3 lit = albedo * linearVertexColour(in.color.rgb, frame) * toLinear(illumination);
    float3 toEye = normalize(frame.cameraPosition - in.worldPosition);
    float3 pointShine = 0.0;
    if (specularMask > 0.0) {
        pointShine = pointSpecular(
            in.worldPosition, normal, toEye, specularPower, pointLights, draw.pointLightCount,
            pointShadows);
    }
    // Specular adds to the stored lit colour, untouched by the texture or vertex colour. Snow
    // has only the point lights' part, in its sheen (docs/skyrim/world/terrain.md#snow-ground).
    float alpha = 1.0;
    if (snow > 0.0) {
        float rim = snowRim(toEye, normalize(in.normal), normal);
        float sheen = frame.snowRim != 0 ? snowSheen(rim, specularMask * pointShine) : 0.0;
        bool packs = draw.packsSnow != 0;
        lit = packs ? lit : addSnowSheen(lit, sheen * snow);
        alpha = packs ? packSnow(snow, sheen) : sceneAlpha(snow, 0.0);
    } else if (specularMask > 0.0) {
        float3 halfVector = normalize(toEye - frame.sunDirection);
        float sunShine = pow(saturate(dot(normal, halfVector)), specularPower);
        float3 shine = frame.sunColor * sunShine * shadow + pointShine;
        lit = toLinear(toGamma(lit) + specularMask * shine);
    }
    return float4(clampLitOutput(applyFog(lit, in.worldPosition, frame)), alpha);
}

// Water: WATR colors and shading over three scrolling noise layers: the record's noise
// normal maps, or sine waves with the same wind, tile size, and slope until they load
// (docs/skyrim/rendering/water.md). Scene depth, when bound, sets the see-through depth.

typedef struct
{
    float4 position [[position]];
    float3 worldPosition;
} WaterVertexOut;

vertex WaterVertexOut waterVertex(
    StaticVertexIn in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant WaterDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]])
{
    WaterVertexOut out;
    float4 world = draw.modelMatrix * float4(in.position, 1.0);
    out.position = frame.viewProjectionMatrix * world;
    out.worldPosition = world.xyz;
    return out;
}

// Three waves per layer, spread around the wind direction, so no single crest repeats.
static float3 waterNormal(float2 xy, float time, constant WaterDrawUniforms &draw)
{
    constexpr float tau = 6.2831853;
    float2 slope = 0.0;
    float2 flowing = xy - draw.flowVelocity * time;
    for (int layer = 0; layer < 3; ++layer) {
        float tile = max(draw.uvScales[layer], 50.0);
        float strength = draw.amplitudes[layer] * 0.08;
        for (int wave = 0; wave < 3; ++wave) {
            float angle = draw.windDirections[layer] + (float(wave) - 1.0) * 0.6;
            float2 direction = float2(cos(angle), sin(angle));
            float waveLength = tile * (1.0 - 0.3 * float(wave));
            float phase = tau * (dot(direction, flowing) / waveLength -
                                 draw.windSpeeds[layer] * time * (1.0 + 0.4 * float(wave)));
            slope += direction * (strength * cos(phase));
        }
    }
    return normalize(float3(-slope, 1.0));
}

// Where one noise layer samples its map: tiles of its UV scale, scrolled along its wind.
static float2 waterLayerUV(float2 xy, float time, constant WaterDrawUniforms &draw, int layer)
{
    float2 flowing = xy - draw.flowVelocity * time;
    float tile = max(draw.uvScales[layer], 50.0);
    float angle = draw.windDirections[layer];
    return fract(flowing / tile + float2(sin(angle), cos(angle)) * draw.windSpeeds[layer] * time);
}

// The NAM2-NAM4 noise maps, combined as the game does: the first layer bends the up
// vector by its amplitude, and layers 2 and 3 add their whole vector, not only their slope
// (docs/skyrim/rendering/water.md#colour-chain).
static float3 waterNoiseNormal(
    float2 xy,
    float time,
    constant WaterDrawUniforms &draw,
    texture2d<float> layer0,
    texture2d<float> layer1,
    texture2d<float> layer2,
    sampler trilinear)
{
    const float3 up = float3(0.0, 0.0, 1.0);
    float3 n0 = layer0.sample(trilinear, waterLayerUV(xy, time, draw, 0)).xyz * 2.0 - 1.0;
    float3 n1 = layer1.sample(trilinear, waterLayerUV(xy, time, draw, 1)).xyz * 2.0 - 1.0;
    float3 n2 = layer2.sample(trilinear, waterLayerUV(xy, time, draw, 2)).xyz * 2.0 - 1.0;
    return normalize(
        up + draw.amplitudes.x * (n0 - up) + draw.amplitudes.y * n1 + draw.amplitudes.z * n2);
}

// One exterior cell, in game units.
constant float waterCellSize = 4096.0;

// A river cell's flow map, the maps of the cells east, south, and south-east of it, and
// the flow noise.
struct WaterFlowMaps
{
    texture2d<float> here;
    texture2d<float> east;
    texture2d<float> south;
    texture2d<float> southEast;
    texture2d<float> noise;
};

// One flow-map texel. A tap past the cell's east or south edge reads the next cell's
// map; a cell without one reads zero, as the game's shared atlas does.
static float4 waterFlowTexel(float2 uv, WaterFlowMaps maps, float3 neighbours)
{
    constexpr sampler texel(filter::nearest, address::clamp_to_edge);
    bool east = uv.x >= 1.0;
    bool south = uv.y >= 1.0;
    float2 local = uv - float2(east ? 1.0 : 0.0, south ? 1.0 : 0.0);
    if (east && south) {
        return neighbours.z > 0.5 ? maps.southEast.sample(texel, local, level(0.0)) : float4(0.0);
    }
    if (east) {
        return neighbours.x > 0.5 ? maps.east.sample(texel, local, level(0.0)) : float4(0.0);
    }
    if (south) {
        return neighbours.y > 0.5 ? maps.south.sample(texel, local, level(0.0)) : float4(0.0);
    }
    return maps.here.sample(texel, local, level(0.0));
}

// A river's flow normal (docs/skyrim/rendering/game-screen-effects.md#water-flow-maps). Four
// flow-map texels, half a texel apart, each turn and scroll the flow noise; tent weights
// blend them, so no seam shows. `mixWeight` is the blended blue channel.
static float3 waterFlowNormal(
    float2 xy,
    float gameSeconds,
    constant WaterDrawUniforms &draw,
    WaterFlowMaps maps,
    sampler trilinear,
    thread float &mixWeight)
{
    float2 local = (xy - draw.modelMatrix[3].xy) / waterCellSize;
    float2 uv = float2(local.x, 1.0 - local.y);
    float2 tent = 1.0 - abs(2.0 * fract(64.0 * uv) - 1.0);
    float halfStep = 1.0 / 128.0;
    bool blendsNormals = draw.flow.z > 0.5;
    float recordScale = sqrt(max(1.01 - draw.flow.y, 0.0));
    float2 position = float2(xy.x, -xy.y) / waterCellSize * 64.0;
    float clock = gameSeconds * 0.001;
    const float4 rates = float4(8.0, 8.48, 10.64, 9.92);
    const float4 offsets = float4(0.0, 0.62, 0.27, 0.0);
    const float2 steps[4] = {
        float2(0.0), float2(halfStep, 0.0), float2(0.0, halfStep), float2(halfStep)};
    float4 weights = float4(
        tent.x * tent.y, (1.0 - tent.x) * tent.y, tent.x * (1.0 - tent.y),
        (1.0 - tent.x) * (1.0 - tent.y));
    float2 slope = 0.0;
    mixWeight = 0.0;
    for (int tap = 0; tap < 4; ++tap) {
        float4 flow = waterFlowTexel(uv + steps[tap], maps, draw.flowNeighbours.xyz);
        float2 direction = flow.xy * 2.0 - 1.0;
        float2 scaled = position * (blendsNormals ? recordScale : sqrt(max(1.01 - flow.z, 0.0)));
        float2 noiseUV = float2(
            direction.x * scaled.x - direction.y * scaled.y,
            direction.x * scaled.y + direction.y * scaled.x);
        noiseUV.x -= clock * flow.a * rates[tap];
        noiseUV += offsets[tap];
        slope += maps.noise.sample(trilinear, noiseUV).xy * weights[tap];
        mixWeight += flow.z * weights[tap];
    }
    float2 spread = tent * tent + (1.0 - tent) * (1.0 - tent);
    slope = (slope - 0.5) / max(sqrt(spread.x * spread.y), 1.0e-3);
    return float3(slope, sqrt(saturate(1.0 - dot(slope, slope))));
}

// The surface normal of flow-mapped water: the flow normal near the camera, the raw
// first noise layer past 8192 units. `wind` is the normal of the three wind layers.
static float3 waterFlowSurfaceNormal(
    float3 wind,
    float3 raw,
    float2 xy,
    float2 clockAndDistance,
    constant WaterDrawUniforms &draw,
    WaterFlowMaps maps,
    sampler trilinear)
{
    float far = clamp(draw.amplitudes.w, 1.0, 8191.0);
    float distanceBlend = saturate((clockAndDistance.y - 8192.0) / (far - 8192.0));
    float opacity = draw.surface.x;
    float depthFade = saturate((1.0 - distanceBlend) * (1.0 - opacity) + opacity);
    float strength = 1.0 + draw.flow.w * (depthFade - 1.0);
    float mixWeight;
    float3 flow = waterFlowNormal(xy, clockAndDistance.x, draw, maps, trilinear, mixWeight);
    flow.xy *= max(strength, 0.4);
    flow.z = sqrt(saturate(1.0 - dot(flow.xy, flow.xy)));
    float3 near = flow;
    if (draw.flow.z > 0.5) {
        float3 scaled = normalize(wind * strength + float3(0.0, 0.0, 1.0));
        near = normalize(scaled + saturate(mixWeight) * (flow - scaled));
    }
    return normalize(mix(raw, near, distanceBlend));
}

// One ring around a point: a wave crest that runs out at the displacement velocity, as
// wide as the starting size, fading with the dampener over its life and with distance.
static float2 waterRingSlope(float2 xy, float4 ring, constant WaterDrawUniforms &draw)
{
    float2 offset = xy - ring.xy;
    float distanceOut = length(offset);
    float width = max(draw.displacement.x, 4.0);
    float front = ring.z * max(draw.displacement.z, 8.0);
    float band = (distanceOut - front) / width;
    if (abs(band) > 3.0 || distanceOut < 0.001) {
        return 0.0;
    }
    float life = pow(saturate(draw.displacement.w), ring.z * 30.0) * saturate(1.0 - ring.z / 3.0);
    float spread = 1.0 / (1.0 + distanceOut * max(draw.rings.x, 0.0) * 0.01);
    float wave = cos(band * 3.1415927) * exp(-band * band);
    return offset / distanceOut * (wave * ring.w * max(draw.displacement.y, 0.2) * life * spread);
}

// Screen-space reflection: the reflected ray steps through the scene drawn before the
// water, with steps that grow by a quarter each time. The first step behind a stored
// surface, and close to it, is the hit. rgb the colour, a its weight, which fades as in
// the game: by the hit's distance from the screen centre and by its length on screen.
static float4 waterScreenReflection(
    float3 origin,
    float3 direction,
    constant FrameUniforms &frame,
    constant WaterDrawUniforms &draw,
    depth2d<float> sceneDepth,
    texture2d<float> sceneColor)
{
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    float stepLength = 24.0;
    float3 point = origin;
    float4 start = frame.viewProjectionMatrix * float4(origin, 1.0);
    float2 startUV = start.xy / max(start.w, 1.0e-4) * float2(0.5, -0.5) + 0.5;
    for (int step = 0; step < 24; ++step) {
        point += direction * stepLength;
        stepLength *= 1.25;
        float4 clip = frame.viewProjectionMatrix * float4(point, 1.0);
        if (clip.w <= 0.0) {
            break;
        }
        float3 ndc = clip.xyz / clip.w;
        float2 uv = ndc.xy * float2(0.5, -0.5) + 0.5;
        if (any(uv < 0.0) || any(uv > 1.0)) {
            break;
        }
        float stored = sceneDepth.sample(nearest, uv);
        if (stored >= 1.0 || ndc.z <= stored) {
            continue;
        }
        float pointDepth = draw.depthUnproject.y / (ndc.z + draw.depthUnproject.x);
        float surfaceDepth = draw.depthUnproject.y / (stored + draw.depthUnproject.x);
        if (pointDepth - surfaceDepth > stepLength * 2.0) {
            break;
        }
        float centre = min(2.0 * length(uv - 0.5), 1.0);
        float lengthFade = saturate(1.0 - length(uv - startUV));
        return float4(sceneColor.sample(linear, uv).rgb, (1.0 - centre * centre) * lengthFade);
    }
    return 0.0;
}

fragment float4 waterFragment(
    WaterVertexOut in [[stage_in]],
    constant FrameUniforms &frame [[buffer(BufferIndexFrameUniforms)]],
    constant WaterDrawUniforms &draw [[buffer(BufferIndexDrawUniforms)]],
    depth2d<float> sceneDepth [[texture(TextureIndexSceneDepth)]],
    texture2d<float> sceneColor [[texture(TextureIndexSceneColor)]],
    texture2d<float> noise0 [[texture(TextureIndexSurfaceNormal)]],
    texture2d<float> noise1 [[texture(TextureIndexSurfaceGlow)]],
    texture2d<float> noise2 [[texture(TextureIndexSurfaceDetail)]],
    texture2d<float> flowMap [[texture(TextureIndexWaterFlowMap)]],
    texture2d<float> flowNoise [[texture(TextureIndexWaterFlowNoise)]],
    texture2d<float> flowEast [[texture(TextureIndexWaterFlowEast)]],
    texture2d<float> flowSouth [[texture(TextureIndexWaterFlowSouth)]],
    texture2d<float> flowSouthEast [[texture(TextureIndexWaterFlowSouthEast)]],
    texturecube<float> environment [[texture(TextureIndexWaterCubeMap)]],
    sampler trilinear [[sampler(SamplerIndexTrilinear)]])
{
    if (debugViewActive) {
        // A water plane is flat and untextured, so the normal is the plane's
        // own up and there is no meaningful texcoord or mip level to report.
        DebugSurface surface = {
            in.worldPosition, float3(0.0, 0.0, 1.0), float2(0.0), 0.0, uint(RenderLayerBitWater)};
        return debugViewColor(frame, surface);
    }
    float3 toCamera = frame.cameraPosition - in.worldPosition;
    float distanceOut = length(toCamera);
    float3 view = toCamera / max(distanceOut, 1.0e-4);
    float time = frame.animationTime;
    const float3 up = float3(0.0, 0.0, 1.0);
    float3 normal = waterNormal(in.worldPosition.xy, time, draw);
    float3 raw = up;
    if (draw.detail.w > 0.5) {
        normal =
            waterNoiseNormal(in.worldPosition.xy, time, draw, noise0, noise1, noise2, trilinear);
        raw = noise0.sample(trilinear, waterLayerUV(in.worldPosition.xy, time, draw, 0)).xyz * 2.0 -
              1.0;
    }
    if (draw.flow.x > 0.5) {
        WaterFlowMaps maps = {flowMap, flowEast, flowSouth, flowSouthEast, flowNoise};
        float2 clockAndDistance = float2(frame.timeOfDayHours * 3600.0, distanceOut);
        normal = waterFlowSurfaceNormal(
            normal, raw, in.worldPosition.xy, clockAndDistance, draw, maps, trilinear);
    }

    // The water under this pixel: along the view ray and straight down. With no scene
    // depth, a middle depth stands in.
    float fogFar = max(draw.depthAndSun.z, 1.0);
    float path = fogFar * 0.7;
    float vertical = path * abs(view.z);
    float surfaceDepth = dot(-toCamera, frame.cameraForward);
    if (draw.depthAndSun.w > 0.5) {
        float stored = sceneDepth.read(uint2(in.position.xy));
        float behind = draw.depthUnproject.y / (stored + draw.depthUnproject.x);
        float facing = max(dot(-view, frame.cameraForward), 0.05);
        path = max(behind - surfaceDepth, 0.0) / facing;
        vertical = path * abs(view.z);
    }
    float sPath = saturate(path / fogFar);
    float sVert = saturate(vertical / fogFar);
    float4 depthWeight = mix(1.0, float4(sPath, sPath, sVert, sVert), draw.depthWeights);

    normal = normalize(up + depthWeight.z * (normal - up));
    float2 ringSlope = 0.0;
    uint ringCount = min(uint(draw.rings.z), uint(WaterConstantMaxRipples));
    for (uint ring = 0; ring < ringCount; ++ring) {
        ringSlope += waterRingSlope(in.worldPosition.xy, draw.ripples[ring], draw);
    }
    normal = normalize(float3(normal.xy / max(normal.z, 0.05) + ringSlope, 1.0));
    if (view.z < 0.0) {
        normal = -normal;
    }

    // The body has no light of its own; the water fog hides the ground with depth.
    float3 body = mix(draw.shallowColor, draw.deepColor, sPath);
    float fogSpan = fogFar - draw.depthAndSun.y;
    float fogPower = max(4.0 * draw.chain.y, 1.0);
    float waterFog =
        1.0 - pow(saturate((fogFar - path) / (abs(fogSpan) > 0.0 ? fogSpan : 1.0e-5)), fogPower);

    float k = draw.chain.x;
    float3 reflectionNormal = float3(k * normal.xy, 1.0 - k + k * normal.z);
    float3 mirrored = reflect(-view, reflectionNormal);
    // Without a cube map, as with the cube switch off, the far fog colour stands in.
    float3 environmentColour = frame.fogFarColor;
    if (draw.flowNeighbours.w > 0.5) {
        environmentColour = toGamma(environment.sample(trilinear, mirrored).rgb) * 1.2;
    }
    if (frame.screenSpaceReflections != 0 && draw.depthAndSun.w > 0.5) {
        float4 hit = waterScreenReflection(
            in.worldPosition, normalize(mirrored), frame, draw, sceneDepth, sceneColor);
        environmentColour = mix(environmentColour, toGamma(hit.rgb), hit.a);
    }
    float3 reflection = mix(draw.reflectionColor, environmentColour, draw.surface.z);

    float falloff = clamp(draw.amplitudes.w, 1.0, 8191.0);
    float fade = saturate((distanceOut - 8192.0) / (falloff - 8192.0));
    float baseReflect = draw.surface.y;
    float fresnel = baseReflect + (1.0 - baseReflect) * pow(1.0 - saturate(dot(normal, view)), 5.0);
    float weight = 1.0 - fade + fade * fresnel * depthWeight.x;

    float3 sun = frame.sunColor * clamp(5.0 * draw.chain.z, 0.0, 5.0);
    if (draw.chain.z <= 0.01) {
        sun = 0.0;
    }
    float highlight =
        pow(saturate(dot(reflect(-view, normal), -frame.sunDirection)), draw.surface.w) *
        draw.depthAndSun.x;
    const float3 sparkleDirection = normalize(float3(-0.099, -0.099, 0.99));
    float sparkle =
        pow(saturate(dot(normal, sparkleDirection)), max(draw.detail.z, 1.0)) * draw.detail.y;
    float3 sunTerms = sun * (highlight + sparkle) * depthWeight.w;

    if (draw.rings.w > 0.5) {
        // Refraction: the ground under the moved point. A moved point that lands on
        // something in front of the water keeps the straight sample.
        float2 screen = in.position.xy / float2(sceneColor.get_width(), sceneColor.get_height());
        float3 moved = in.worldPosition + float3(normal.xy * (depthWeight.y * draw.detail.x), 0.0);
        float4 clip = frame.viewProjectionMatrix * float4(moved, 1.0);
        float2 bent = clamp(clip.xy / max(clip.w, 1.0e-4) * float2(0.5, -0.5) + 0.5, 0.0, 1.0);
        constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);
        constexpr sampler nearestClamp(filter::nearest, address::clamp_to_edge);
        float stored = sceneDepth.sample(nearestClamp, bent);
        float bentDepth = draw.depthUnproject.y / (stored + draw.depthUnproject.x);
        float2 under = bentDepth > surfaceDepth ? bent : screen;
        float3 refraction = toGamma(sceneColor.sample(linearClamp, under).rgb) * 1.2;
        float3 water = mix(refraction, body, waterFog);
        float3 colour = mix(water, reflection, weight) + sunTerms;
        return float4(clampLitOutput(applyFog(toLinear(colour), in.worldPosition, frame)), 1.0);
    }
    // Without the scene copy the ground shows through the blend, by the same shares.
    float alpha = 1.0 - (1.0 - weight) * (1.0 - waterFog);
    float3 colour = ((1.0 - weight) * waterFog * body + weight * reflection) / max(alpha, 1.0e-4);
    colour += sunTerms;
    return float4(clampLitOutput(applyFog(toLinear(colour), in.worldPosition, frame)), alpha);
}
