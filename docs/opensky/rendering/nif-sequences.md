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

OpenSky reads past tangents and samples linearly.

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
