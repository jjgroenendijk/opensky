---
type: Subsystem
title: Trees in the wind
description: How tree leaves and bones move - the TREE record values, the Tree_Anim wind
  weight, the game's motion rule, and what OpenSky draws.
tags: [rendering, trees, wind, weather]
---

# Trees in the wind

A tree's leaves move along their own normals, and a skinned tree's bones turn a little. The
weather's wind plays no part. Grass has its own wind
([scene drawing](scene-drawing.md)).

## What the data gives

A `TREE` record's `CNAM` holds twelve floats (UESP,
[TREE](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/TREE)): trunk flexibility, branch
flexibility, trunk amplitude, front, back, and side amplitude, front, back, and side frequency,
leaf flexibility, leaf amplitude, and leaf frequency. For example, `TreePineForest01` has front
0.135, back 0.18, and side 0.153 amplitude, frequencies near 2, leaf amplitude 4.5, and leaf
frequency 1.75. Its trunk values are 0.

The Creation Kit wiki ([Tree](https://ck.uesp.net/wiki/Tree)) says:

- leaf amplitude and frequency move the parts of the mesh converted to `BSLeafAnimNode` and
  vertex painted;
- trunk and branch flexibility move the bones of a skinned `BSTreeNode` mesh, the trunk only
  sideways;
- the weather's wind speed moves `BSTreeNode` trees, and may or may not move leaves.

In the game the weather's wind moves neither ([the game's tree motion](#the-games-tree-motion)).

A shape with the shader flag `SLSF2` bit 29 (`Tree_Anim`) stores the leaf's wind weight in its
vertex alpha, not its opacity ([NIF](../formats/nif.md)). OpenSky keeps that alpha and draws the
shape opaque.

The game draws these leaf and branch cards double-sided and alpha-tested, with no blending: a
texel stays when its texture alpha is above 112 of 255. The kept texels write depth, so depth
of field, fog, and the other screen effects see the leaves
([post effects](post-effects.md#what-the-depth-holds)). In the vanilla pine meshes, such as
`treepineforest01.nif` to `treepineforest05.nif`, every shape tests and writes depth: the
skinned trunk and cards and their unskinned copies. Of the vanilla tree, plant, and grass
meshes, only decal overlays clear the depth write flag: lichen and ivy on logs and on hollow,
uprooted, and broken trees, and mountain moss covers.

## The game's tree motion

The weather's wind does not reach trees. The tree wind magnitude is fixed at 3, its scale at
0.03, and its direction at world +Y. Only console commands change them; the scale is then
`clamp(magnitude x 0.01, 0, 0.1)`. The weather's wind speed moves grass and precipitation,
and its direction only precipitation.

`CNAM` keeps its order. The game derives slots 3 to 9 from the two flexibilities, and the
vanilla values already follow the rule:

- trunk amplitude = 0.04 x trunk flexibility;
- back = `clamp(0.04 x branch flexibility, 0, 0.4)`, front = 0.75 x back, side = 0.85 x back;
- front and back frequency = `clamp(0.5 x branch flexibility, 0, 5)`, side frequency = 0.8 x
  that.

Leaf flexibility and the trunk values play no part in the motion.

### Leaves

Only vertices of a shape with the tree animation flag move, weighted by their vertex alpha:

```text
offset = (2 n - 1) x alpha x A x [g(1.8 f T + p) + 0.1 g(4.5 f T + p)]
g(u)   = w^2 (3 - 2 w),   w = |2 frac(u + 0.5) - 1|
```

- `n` is the stored vertex normal, so a leaf moves along its own normal. `g` runs from 0 to 1,
  so the offset always points outwards.
- `p` is x + y + z of the vertex in model space, `f` the `TREE` leaf frequency, and `T` the
  tree node's own clock in seconds, which starts at a random value.
- `A = clamp((1 - (d - 3600) / 1000) x a, 0, a)`, with `d` the camera distance. So leaves
  move fully up to 3600 units and stop at 4600 (INI leaf dampen distances). A negative `a`
  passes through unfaded.
- `a = leaf amplitude x 0.25 x (sin pi x + sin 3 pi x + sin 5 pi x + sin 7 pi x)`, with
  `x = 0.03 T`. Its peak is 0.74, its mean size 0.27, and its period 66.7 s.

Example: `TreePineForest01` has leaf amplitude 4.5, so its leaves move about 1.2 units on
average and 3.3 at most. A shape that is not under a leaf node gets `A = 1`, `f = 1`, and
`T = 0`: a fixed offset with no motion.

### Bones

The bones of a skinned tree move only within the tree mid-LOD distance (9999999 in the
install), in a time budget of 1.5 ms per frame. Per bone, `u = 0.03 x (T + a random per-bone
offset)`, and

```text
G(u) = cos(pi u) cos(3 pi u) cos(5 pi u) cos(7 pi u) - 0.1 sin(25 pi u)
```

`G` is mostly small (mean size 0.17) and peaks at 1 when `u` is a whole number: a gust about
every 14.8 s at frequency 2.25.

- Rotation 1 turns by `G(u x front or back frequency) x amplitude` about an axis across the
  wind. The amplitude lies between front and back by the angle between the bone and the wind;
  a bone that points along the wind uses the back frequency.
- Rotation 2 turns by `G(u x side frequency) x side amplitude` about the vertical.
- The two blend by `|cos(bone-to-wind angle)|`.

With amplitude 0.18 the peak is about 10 degrees, and the usual motion is about 1 to 2
degrees. There is no whole-tree tilt.

## OpenSky and the game

OpenSky moves leaves by the game's rule in the static and skinned vertex shaders, before the
model transform. The tree's clock starts at a point picked from the reference's position, so
neighbouring trees do not move together. The weather's wind moves no tree.

The skinned vertex shader turns each bone of a skinned tree by the game's rule, about the
bone's pivot in the bind pose. Two parts are OpenSky's own choice:

- A bone's direction is the flat direction from the tree's origin to its pivot. A bone on
  the trunk's axis counts as pointing along the wind.
- Each bone turns alone. A branch does not also follow the turn of the bone it hangs from.

[WARNING] The shadow pass and the motion vectors for upscaling draw the bones still.

## Reading it

`state frame` shows `treeWind`: the `leafDampenStart` and `leafDampenEnd` distances, the
fixed `boneWind` direction, and `bonesMove`.
