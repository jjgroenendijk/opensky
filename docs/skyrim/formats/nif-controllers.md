---
type: File Format
title: NIF controllers and interpolators
description: The animation controller and interpolator blocks of Skyrim SE meshes beside
  the transform and particle controllers, and how the game applies them.
tags: [format, mesh, animation]
---

# NIF controllers and interpolators

A controller animates one value of its target object over time. Most controllers read
their keys through one interpolator. The transform controller is on the
[NIF](nif.md#camera-animation) page. The particle controllers are on the
[NIF particle systems](nif-particles.md) page. Named sequences are on the
[NIF sequences](nif-sequences.md) page.

Reference: NifTools [`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml),
develop commit `292bb9403cbf4052c58d66e80906b6bde1700779`. The layouts were confirmed by
decoding every block of every vanilla mesh and reporting a block whose bytes are not used up
exactly.

## Time controller

Every controller starts with the `NiTimeController` fields, 26 bytes:

| Field | Type |
| --- | --- |
| Next controller | Ref |
| Flags | uint16 |
| Frequency, phase, start time, stop time | 4 x float32 |
| Target | Ptr |

Flag bits 1 and 2 are the cycle: 0 loop, 1 reverse, 2 clamp. Bit 3 is active. Bit 5 says
that an `NiControllerManager` feeds the controller from a sequence. A controller with one
interpolator (`NiSingleInterpController`) adds the interpolator Ref.

## Controllers

After the time controller fields:

| Block | Fields |
| --- | --- |
| `BSEffectShaderPropertyFloatController`, `BSLightingShaderPropertyFloatController` | Interpolator, uint32 controlled variable |
| `BSEffectShaderPropertyColorController`, `BSLightingShaderPropertyColorController` | Interpolator, uint32 controlled colour |
| `BSNiAlphaPropertyTestRefController` | Interpolator |
| `BSFrustumFOVController` | Interpolator |
| `NiFloatExtraDataController` | Interpolator, string index of the extra data name |
| `BSLagBoneController` | float32 linear velocity, linear rotation, maximum distance |
| `BSProceduralLightningController` | 9 interpolator Refs, uint16 x 3, float32 x 5, uint8 x 3, shader property Ref |
| `NiBSBoneLODController` | uint32 LOD, uint32 level count, uint32 group count, then per level a Ref list |
| `NiControllerManager` | uint8 cumulative, Ref list of sequences, Ref to the object palette |

The lightning interpolators drive, in order: generation, mutation, subdivision, branches,
branch variation, length, length variation, width, and arc offset. Its other fields are
subdivisions, branches, branch variation, length, length variation, width, child width
multiplier, arc offset, and three flags: fade main bolt, fade child bolts, animate arc
offset.

`NiDefaultAVObjectPalette` names the objects a manager's sequences animate: a scene Ptr,
then a uint32 count of pairs, each a `SizedString` name and an object Ptr.

## Interpolators

| Block | Fields |
| --- | --- |
| `NiBlendFloatInterpolator`, `NiBlendBoolInterpolator`, `NiBlendPoint3Interpolator` | uint8 flags, uint8 array size, float32 weight threshold, then items unless flag bit 0 is set, then the value |
| `NiPathInterpolator` | uint16 flags, int32 bank direction, float32 maximum bank angle, float32 smoothing, int16 follow axis, path data Ref, percent data Ref |
| `NiLookAtInterpolator` | uint16 flags, look-at Ptr, string index of the look-at name, a rest transform (32 bytes), three interpolator Refs |

A blend interpolator with flag bit 0 (manager controlled) stores no items. One that stores
items has a uint8 interpolator count, uint8 single index, int8 high and next-high
priorities, float32 single time, high weight sum, next-high weight sum, and high ease
spinner, then 17 bytes per item: Ref, weight, normalised weight, uint8 priority, ease
spinner. The value is a float32, a uint8 (2 is unset), or a Vector3. Every vanilla blend
interpolator is manager controlled.

The path data is an `NiPosData`, a `KeyGroup<Vector3>`. The percent data is an
`NiFloatData`: the fraction of the path at each time. The path flags (nif.xml `PathFlags`) are
bit 3 bank, bit 4 constant velocity, bit 5 follow, and bit 6 flip. The bank direction is -1 or 1,
and the maximum bank angle is in radians. The follow axis is 0 for X, 1 for Y, 2 for Z.

The look-at flags (nif.xml `LookAtFlags`) are bit 0 flip, bit 1 Y axis, and bit 2 Z axis; with
neither axis bit, the node looks along X. The three interpolators give the node's translation,
roll, and scale. A target Ptr of -1 is resolved by the look-at name.

## What the controllers drive

- Cinematic cameras. A camera on a path moves by its percent keys
  ([the place on a path](#the-place-on-a-path)). A `BSFrustumFOVController` on the
  camera's chain gives the horizontal field of view in degrees.
- Sequences. `BSNiAlphaPropertyTestRefController` keys set an animated shape's alpha
  test threshold (0 to 255). `NiFloatExtraDataController` keys feed the
  extra data they name. When that name starts with `hkVis:`, the rest is a node name, and a
  value below 0.5 hides the node. On the install, 160 controllers name an `hkVis:` value,
  for example in the werewolf `skeleton.nif` and the Dawnguard castle entrance dial
  `cassecentrancedialcm.nif`.
- A manager-controlled particle controller reads its keys from the sequence through the
  blend interpolator it points at.
- Lightning bolts. A `BSProceduralLightningController` is fed by the interpolator IDs
  `Generation`, `Mutation`, `ArcOffset`, `Length`, and `Width`.

### The place on a path

The percent comes from the percent keys, with their own key type.

Without constant velocity, the percent is compared with the times of the position keys as they are.
It is not scaled between the first and the last key. At or before the first key time the place is
the first point, and at or after the last key time it is the last point. Between two keys, the share
of the time is the share on the curve.

With constant velocity, equal fractions cover equal distances, and the key times play no part. The
percent is brought into the range from 0 to 1 first:

- 0 is the start of the path and exactly 1 is its end.
- Above 1, only the fraction stays. So 1.25 becomes 0.25, and 2.0 is the start.
- Below 0, the fraction gets 1 added. So -0.25 becomes 0.75. A whole negative number, such as -1, is
  the end.

Then the place is found by length:

1. The length of a segment is the integral of the curve's speed, with the curve type of the keys.
   For linear keys that is the straight distance between the two points. The integral takes five
   Gauss-Legendre points over the whole segment. The game adds the lengths up in a table once, when
   the path loads:

   | Place in the segment | 0.04691 | 0.23077 | 0.5 | 0.76923 | 0.95309 |
   | --- | --- | --- | --- | --- | --- |
   | Weight | 0.11846 | 0.23931 | 0.28444 | 0.23931 | 0.11846 |

2. The percent times the whole length is the target. The segment is the first one whose running
   total is at or above the target.
3. The place in the segment starts as the linear share of its length. Newton steps, at most 32,
   correct it until the error is 0.0001 units or less. The error is the length from the start of the
   segment to the place, taken with the same five points, minus the length wanted. Each step
   subtracts the error divided by the speed at the place.

### Shader property controllers

A shader property's controller chain starts at its `NiObjectNET` controller ref. Each
`BSEffectShaderProperty...Controller` or `BSLightingShaderProperty...Controller` drives one
value. An active controller (flag bit 3) that no manager feeds (bit 5 clear) and whose
interpolator has more than one key plays on its own clock: its frequency, phase, start, stop,
and cycle type map the animation time into the keys. A manager-fed controller plays
only through its sequence ([NIF sequences](nif-sequences.md)).

#### The value of a lighting controller

The controlled variable of a `BSLightingShaderPropertyFloatController` is one of these numbers. Some
values exist only for one shader type:

| Number | Value | Shader type |
| --- | --- | --- |
| 0 | Refraction strength | Any |
| 1, 2 | Lighting effect 1 (soft light or rim), lighting effect 2 (rim power) | Any |
| 3 | Parallax occlusion scale | 7 |
| 4, 5 | Inner layer thickness, refraction scale | 11 |
| 6, 7 | Inner layer texture scale, U and V | 11 |
| 8 | Environment map scale | 1 and 16 |
| 9, 10 | Glossiness, specular strength | Any |
| 11, 12 | Emissive multiple, alpha | Any |
| 13, 14, 15 | No valid value | None |
| 16, 17, 18, 19 | Sparkle parameters 1 to 4 | 14 |
| 20, 21 | U offset, U scale | Any |
| 22, 23 | V offset, V scale | Any |

- The key value is written as it is, with no limit, scale, or wrap.
- A flag still decides if a value shows. The two lighting effects need the soft light, rim light, or
  back light flag, and the glossiness and specular strength need the specular flag.
- Loading a shape with the specular flag sets a glossiness of 0 or less to 1. The controller does not
  repeat this.
- The environment strength of a multi-layer shape (type 11) and the number of parallax occlusion
  passes have no number. Number 8 does not reach type 11.
- The game does not check the shader type. A number that belongs to another type changes nothing that
  the shape uses.

The weather aurora `meshes\sky\skyrimaurora.nif` has seven float controllers, so its streaks scroll.

### Node controller rules

nif.xml gives the fields but not how the engine applies them. The path, lag bone, and bone LOD
rules below are the game's; the active and look-at rules are a reading of the field names.

- Active. A controller without flag bit 3 leaves its node at rest. A manager-fed controller
  plays only through its sequence.
- Path follow. With bit 5, the node points its follow axis along the path's direction of travel.
  Up stays as close to +Z as the direction allows. Flip (bit 6) points the negative axis forward.
- Path smoothing. With bit 2, the smoothing value s is a share of each segment, the span between
  two path points. Where the segment's own 0 to 1 position t is at most s, or at least 1 - s, the
  direction leans toward the neighbour segment's direction with weight `(s - t) * 0.5 / s`, with
  t measured from the nearer end. At a point the weight is 50%.
- Path bank. With bit 3, the node rolls about its direction by the bank direction (-1 or 1) times
  the maximum bank angle. Where the bend c is below the path's largest bend cMax, the roll is
  scaled by `atan(c / cMax) * 4 / pi`, so the full angle applies at the sharpest turn.
- Look-at. The node turns its look axis toward the target's position in the node's parent space,
  after the keyed nodes move, then rolls by the roll keys. Up stays as close to +Z as it can.
  On the install, the only look-at nodes are the `PreviewCam` cameras of the five forge and
  smelter meshes, aimed at `PreviewCamTarget` along +Z. A game camera never draws them.
- Lag bone. At the start the bone keeps its rest transform under its parent. Each frame:
  - the goal is the rest under the parent's new world transform, and d is the goal minus last
    frame's world position;
  - k is linear velocity times the frame time, a share per second;
  - if `|d| < k` the bone snaps to the goal; if `|d|` is within the maximum distance it moves
    `d * k`; past the maximum, the part of d beyond it is dropped at once and the rest moves by k;
  - with linear velocity 0 the bone stays at its rest;
  - the rotation is a normalised lerp from last frame's world rotation toward the rest, by linear
    rotation times the frame time, clamped to 0 and 1.

  nif.xml's description of linear velocity reads like a time; the game uses it as a rate.
  Vanilla values: `weapons\torch\torch.nif` 9, 0.1, 64; the chaurus `LagBone` 1, 1, 15.
  Lag bones play on placed meshes and effect art. On the 14 creature skeletons that carry one,
  such as the chaurus, the `LagBone` node is outside the Havok rig (37 bones on the chaurus).
- Bone LOD. `BSBoneLODExtraData` pairs a bone name with a camera distance; nif.xml calls the
  block "Unknown". On the install, 52 actor `skeleton.nif` files carry it, and no placed mesh
  does. An entry counts when its distance is above 0 and its name is a bone. Past an entry's
  distance, the rig keeps updating only the bones before the named one, in the rig's order;
  the named bone and every bone after it keep their last pose. The rig orders bones by
  importance, which makes each cut a clean tail. The human rig `skeleton.hkx`
  (a dump of every bone): `Camera3rd [Cam3]` (bone 97) at 128 stops the two camera bones,
  `NPC L Finger00 [LF00]` (67) at 768 stops all 30 fingers, and `NPC Head MagicNode [Hmag]` (49) at
  2048 also stops the toes, twist bones, and weapon nodes. The canine rig: `Canine_JawBone` (31)
  at 800, `Canine_LFrontLegToe` (27) at 2200, and `Canine_LFrontLegPalm` (20) at 3500, which also
  stops the tail. The distance is measured across the ground only (X and Y, not height), and
  divided by the actor's scale, so a large actor keeps its fine bones further away.
- The Creation Kit lists `iBoneLODDistMult`, default 1000
  ([Settings](https://ck.uesp.net/wiki/Category:Settings)). The game reads no value of it.
- The `NiBSBoneLODController` node groups, on the centaur, werewolf, and wolf skeletons only,
  have no effect: the game's update for this controller does nothing.
