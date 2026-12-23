#pragma once

#include "ShaderCommon.h"

// The game's leaf motion (docs/skyrim/world/trees.md#leaves): a leaf vertex moves out along
// its own normal, by its vertex alpha, with a slow swell of the tree's amplitude and two
// fast waves of the leaf frequency. The weather's wind plays no part.

static inline float treeLeafWave(float u)
{
    float w = abs(2.0 * fract(u + 0.5) - 1.0);
    return w * w * (3.0 - 2.0 * w);
}

/// The model-space offset of one vertex at `time`. `motion` is DrawUniforms.windMotion,
/// `dampen` the start and end distance of FrameUniforms.treeWind, and `time` its tree clock,
/// z. The motion pass calls it with last frame's clock too.
static inline float3 treeWindOffsetAt(
    float3 position,
    float3 normal,
    float weight,
    float3 origin,
    float4 motion,
    float2 dampen,
    float time,
    float3 camera)
{
    if (motion.w <= 0.0) {
        return 0.0;
    }
    float amplitude = 1.0;
    float frequency = 1.0;
    float clock = 0.0;
    if (motion.x > 0.5) {
        // Each tree's clock starts at its own point in the 66.7 s swell.
        float start = fract(sin(dot(origin.xy, float2(12.9898, 78.233))) * 43758.5453) * 66.7;
        clock = time + start;
        frequency = motion.w;
        float x = 0.03 * clock * M_PI_F;
        float swell = motion.z * 0.25 * (sin(x) + sin(3.0 * x) + sin(5.0 * x) + sin(7.0 * x));
        float span = max(dampen.y - dampen.x, 1.0);
        float near = 1.0 - (distance(origin, camera) - dampen.x) / span;
        amplitude = swell < 0.0 ? swell : clamp(near * swell, 0.0, swell);
    }
    float phase = position.x + position.y + position.z;
    float wave = treeLeafWave(1.8 * frequency * clock + phase) +
                 0.1 * treeLeafWave(4.5 * frequency * clock + phase);
    return normal * (weight * amplitude * wave);
}

static inline float3 treeWindOffset(
    float3 position,
    float3 normal,
    float weight,
    float3 origin,
    constant DrawUniforms &draw,
    constant FrameUniforms &frame)
{
    return treeWindOffsetAt(
        position, normal, weight, origin, draw.windMotion, frame.treeWind.xy, frame.treeWind.z,
        frame.cameraPosition);
}

// The game's bone motion (docs/skyrim/world/trees.md#bones): each bone of a skinned tree turns
// about its own pivot, across a fixed wind along world +Y and about the vertical.

static inline float treeBoneGust(float u)
{
    float x = M_PI_F * u;
    return cos(x) * cos(3.0 * x) * cos(5.0 * x) * cos(7.0 * x) - 0.1 * sin(25.0 * x);
}

static inline float3x3 treeAxisRotation(float3 axis, float angle)
{
    float s = sin(angle);
    float c = cos(angle);
    float3 a = axis;
    float t = 1.0 - c;
    return float3x3(
        float3(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y),
        float3(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x),
        float3(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c));
}

/// The turn of bone `index`, whose bind pivot is `pivot`, in the tree's model space at
/// `time`. `model` is the instance's model matrix, `amplitude` and `frequency` the draw's
/// treeBoneAmplitude and treeBoneFrequency.
static inline float3x3 treeBoneTurn(
    uint index, float3 pivot, float4x4 model, float4 amplitude, float4 frequency, float time)
{
    float3x3 toModel = transpose(float3x3(model[0].xyz, model[1].xyz, model[2].xyz));
    float3 up = normalize(toModel * float3(0.0, 0.0, 1.0));
    float3 wind = toModel * float3(0.0, 1.0, 0.0);
    wind = normalize(wind - up * dot(wind, up));
    float3 origin = model[3].xyz;
    float start = fract(sin(dot(origin.xy, float2(12.9898, 78.233))) * 43758.5453) * 66.7;
    float offset = fract(sin(float(index) * 12.9898 + 78.233) * 43758.5453) * 66.7;
    float u = 0.03 * (time + start + offset);
    float3 across = pivot - up * dot(pivot, up);
    float spread = length(across);
    float along = spread > 1.0e-3 ? clamp(dot(across / spread, wind), -1.0, 1.0) : 1.0;
    float towardFront = acos(along) / M_PI_F;
    float bendAmplitude = mix(amplitude.y, amplitude.x, towardFront);
    float bendFrequency = along >= 0.0 ? frequency.y : frequency.x;
    float bend = treeBoneGust(u * bendFrequency) * bendAmplitude * abs(along);
    float side = treeBoneGust(u * frequency.z) * amplitude.z * (1.0 - abs(along));
    return treeAxisRotation(up, side) * treeAxisRotation(normalize(cross(up, wind)), bend);
}

/// How many bones of the tree's list move, the first ones: `amplitude.w` is the length of the
/// list, `share` the draw's treeBoneShare.
static inline uint treeMovingBones(
    float4 amplitude, float4 share, float4x4 model, float3 camera)
{
    float3 center = (model * float4(share.xyz, 1.0)).xyz;
    float detail = distance(center, camera) * share.w;
    return uint(amplitude.w * clamp((0.15 - detail) * 10.0, 0.0, 1.0));
}

/// A skinned tree's bone `index` turned in the wind, then turned with each bone it hangs from,
/// as the game turns each bone in its parent's frame. `pivots[i].w` is
/// MeshSkinning.treeBoneLink, and only the bones with a rank below `moving` turn. Moves
/// `position` and returns the whole turn, for normals.
static inline float3x3 treeBoneChain(
    uint index,
    thread float3 &position,
    const device float4 *pivots,
    uint moving,
    float4x4 model,
    float4 amplitude,
    float4 frequency,
    float time)
{
    float3x3 total = float3x3(1.0);
    uint bone = index;
    for (uint depth = 0; depth < 16; ++depth) {
        float4 pivot = pivots[bone];
        uint link = uint(pivot.w);
        uint rank = link >> 12;
        if (rank > 0 && rank <= moving) {
            float3x3 turn = treeBoneTurn(bone, pivot.xyz, model, amplitude, frequency, time);
            position = turn * (position - pivot.xyz) + pivot.xyz;
            total = turn * total;
        }
        uint parent = link & 4095;
        if (parent == 0) {
            break;
        }
        bone = parent - 1;
    }
    return total;
}
