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
Grass is different: the weather's wind speed sets its sway strength, but its direction is fixed
at world +Y ([grass](../engine/grass.md)).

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
- The factors 1.8 and 4.5 are `0.6 M` and `1.5 M`, with `M` the tree wind magnitude, 3. The
  shader gets `6 T` and multiplies it by `0.1 M f` and `0.25 M f`. A console change of `M` so
  changes the flutter rate, not only the size. For the road pine `TreePineForestSnowL03`, leaf
  frequency 2, the two waves run at 3.6 Hz and 9 Hz, the second at a tenth of the weight.
- The offset is added in model space, so the reference's scale scales it too.
- The motion vectors run the same formula with the clock of the previous draw. After each draw
  the game copies the current clock into the previous one, so a second draw in the same frame,
  such as a shadow pass, has no leaf motion.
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

Each tree's clock `T` is in seconds, kept per tree node, and starts at a random value. It moves by
the world frame time, the same time the physics step gets, which includes the time multiplier, so
it stops while the game is paused. It moves only on frames when the tree gets its turn. The budget
for all trees is `35 ms - (frame time - the trees' own cost last frame)`, kept within 0 to 1.5 ms,
and 0 while a pause-like state is on. Slow time so gives the trees more budget. Leaf trees take
their turns first, then the skinned trees with bones, which run only while time is left. The budget
is checked before every fourth tree, so up to three more trees run after it is spent. So on a frame
longer than about 35 ms (under about 28 frames a second) no tree moves, and a tree can also miss a
frame when the budget runs out before its turn. A tree that is skipped loses that time and never
catches up, so trees can lag behind but never run fast. Leaves use the same clock.

For example, a frame of 20 ms with trees that cost 0.5 ms leaves `35 - 19.5 = 15.5` ms, kept to
1.5 ms, and the trees move by 20 ms. A frame of 0.87 s leaves nothing, and every tree keeps its
pose.

Example: the road pine `TreePineForestSnowL03` has branch flexibility 3.25, so its front and back
frequency is 1.625 and its side frequency 1.3. Its front, back, and side amplitudes are 0.0975,
0.13, and 0.11. Its front and back turn repeats every 41 s and peaks once every 20.5 s, with parts
of 20.5 s down to 2.6 s and a small ripple of 1.64 s. Its side turn has parts of 25.6 s down to
3.2 s and a ripple of 2.05 s. The largest swing is about 0.13 radians (7.4 degrees), and the usual
motion is about 1 degree. `TreePineForestSnowL01` and `L02` are a little lower, and `L04` is the
same as `L03`.

The game writes each bone's turn into the bone node's local rotation, after the bone's rest
rotation, with the axes in that bone's frame. It keeps the local translation, so a bone turns about
its own node origin. The tree's node update then runs, so a child branch also follows the turn of
each bone it hangs from. A tree may move only part of its bones: by default all of them, cut by
`clamp((0.15 - v) x 10, 0, 1)` of the count, with `v` a value per tree node whose source is unknown.
With `v` of 0.15 or more no bone moves; with `v` of 0.05 or less all of them move. A bone outside
the part that moves keeps its last turn.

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
bone's origin in the bind pose, and then turns it with each bone it hangs from, nearest first, so a
branch follows its parent as in the game. The cell build reads each bone's parent from the mesh's
node tree: the nearest node above it that is also a bone of the skin. OpenSky's own choices:

- A bone's direction is the flat direction from the tree's origin to its pivot. A bone on
  the trunk's axis counts as pointing along the wind. The turn axes are in the tree's frame, not
  the bone's own frame.
- Every bone moves; OpenSky has no per-tree cut of the bone count.
- The tree clock is one clock for all trees, with each tree's start picked from its position. It
  moves by the world frame time on frames that leave a budget of `35 ms - frame time`, kept within
  0 to 1.5 ms, and stands still on the others. The trees cost no CPU time, because the GPU turns
  the bones, so the budget never runs out part way through the trees.

The motion vectors for upscaling turn the bones and move the leaves with last frame's tree clock,
so a swaying branch carries its own motion.

[WARNING] The shadow pass draws the bones still.

## Reading it

`state frame` shows `treeWind`: the tree `clock` beside the `animationTime`, which runs ahead of
it after long frames, the `leafDampenStart` and `leafDampenEnd` distances, the fixed `boneWind`
direction, and `bonesMove`.
