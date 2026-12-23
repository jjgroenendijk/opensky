---
type: Subsystem
title: Trees in the wind
description: How OpenSky moves tree leaves and bones, and the choices it made itself.
tags: [rendering, trees, wind, weather]
---

# Trees in the wind

The game's rules are on [the Skyrim page](../../skyrim/world/trees.md).

OpenSky keeps the vertex alpha of a `Tree_Anim` shape and draws the shape opaque.

## OpenSky and the game

OpenSky moves leaves by the game's rule in the static and skinned vertex shaders, before the
model transform. The tree's clock starts at a point picked from the reference's position, so
neighbouring trees do not move together. The weather's wind moves no tree.

The skinned vertex shader turns each bone of a skinned tree by the game's rule, about the
bone's origin in the bind pose, and then turns it with each bone it hangs from, nearest first, so a
branch follows its parent as in the game. The cell build reads each bone's parent from the mesh's
node tree: the nearest node above it that is also a bone of the skin.

Only the first bones of the tree's second bone list turn, by the
[tree's level of detail](../../skyrim/world/trees.md#bones). The shader works out that number for
each tree from the camera, the field of view and the object fade-out multiplier. The shadow pass
takes the same camera, so a shadow and its tree move the same bones.

OpenSky's own choices:

- A bone's direction is the flat direction from the tree's origin to its pivot. A bone on
  the trunk's axis counts as pointing along the wind. The turn axes are in the tree's frame, not
  the bone's own frame.

- The tree clock is one clock for all trees, with each tree's start picked from its position. It
  moves by the world frame time on frames that leave a budget of `35 ms - frame time`, kept within
  0 to 1.5 ms, and stands still on the others. The trees cost no CPU time, because the GPU turns
  the bones, so the budget never runs out part way through the trees.

The shadow pass turns the bones with the same clock, so a shadow moves with its branch. In a
[complex scene](../../skyrim/formats/body-parts.md#blood-around-a-hit) the clock stands still.

The motion vectors for upscaling turn the bones and move the leaves with last frame's tree clock,
so a swaying branch carries its own motion.

## Reading it

`state frame` shows `treeWind`: the tree `clock` beside the `animationTime`, which runs ahead of
it after long frames, the `leafDampenStart` and `leafDampenEnd` distances, the fixed `boneWind`
direction, `bonesMove`, and `boneDetailPerUnit`: the tree's level of detail value per unit of
distance to the camera.
