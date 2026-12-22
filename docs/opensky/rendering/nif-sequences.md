---
type: Subsystem
title: NIF controller sequences
description: How OpenSky plays a NIF's named animations on interface effect meshes such as
  the perk sky, and how it turns billboard nodes.
tags: [formats, nif, animation, effects]
---

# NIF controller sequences

The layouts are on [the Skyrim page](../../skyrim/formats/nif-sequences.md). OpenSky reads the
sequences to play the interface effect meshes of the [perk sky](../ui/perk-sky.md).

The layouts were confirmed with `openskycli nif <path> --sequences`.

## Sequence block

OpenSky does not read the end of a sequence block (manager ref, accum root name, and more). A
controlled block whose interpolator ref is -1 is skipped.

## Interpolators

A quadratic key keeps its two tangents, and `NIFKeySampler` plays the span between two such keys as
a cubic Hermite curve:

```text
t     = (time - from.time) / (to.time - from.time)
value = from * (2t^3 - 3t^2 + 1) + from.leaving * (t^3 - 2t^2 + t)
      + to * (3t^2 - 2t^3)       + to.arriving * (t^3 - t^2)
```

The first tangent in the file belongs to the span that ends at the key, the second to the span that
starts there. Each one is the change over its whole span, not per second. The camera meshes show
this: at a key with 4.333 s before it and 2.667 s after it, the two tangents are -0.216 and -0.133,
the same ratio as the times.

Example: from 0 at 0 s to 10 at 1 s with both tangents 0, the value at 0.25 s is 1.56, not 2.5.

This holds for the keys of nodes, floats, colours, camera translations and angles, and camera path
points. A shader controller's curve is cut into 8 straight pieces per span when the mesh loads,
because the frame samples those tracks linearly. TBC keys, and rotation keys stored as quaternions,
have no tangents that OpenSky uses: they are blended straight.

`NIFPathLengths` holds the table of segment lengths of a constant speed path, made when the mesh
loads ([the place on a path](../../skyrim/formats/nif-controllers.md#the-place-on-a-path)).

## Billboard nodes

OpenSky reads `mode & 7`. The menu scene has no view direction, so there modes 0 and 2 also
turn +Z at the eye.

OpenSky reads the minimised turn as the shortest rotation that takes the node's authored +Z to
the target, so the node keeps its authored roll. The rigid turn builds the whole frame from the
camera, with +Y toward camera up.

A rigid shape of a static draw turns in the vertex shader
([scene drawing](scene-drawing.md#billboard-shapes)), by the same rules.
The billboards of a placed object that a behaviour graph or a sequence door moves turn
too. Each billboard node becomes its own bone next to the graph's bones or the door's
leaves, and rides the graph bone above it.
