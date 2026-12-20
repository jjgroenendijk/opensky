---
type: Subsystem
title: SWF container in OpenSky
description: How OpenSky keeps SWF file attributes, scales nine-slice sprites in the vertex shader,
  and sweeps the vanilla movies with openskycli.
tags: [format, swf, ui, scaleform]
---

# SWF container (FWS/CWS)

The container layout and the vanilla census are on [the Skyrim page](../../skyrim/formats/swf.md).

The GPU side is on [screen-space UI layer](screen-space-layer.md). The bytecode runtime is on
[AS2 runtime](as2-runtime.md).

## Movie attributes

OpenSky keeps the flags and the Metadata text on the decoded movie. The AS2 runtime cannot
run DoABC code.

The SWF vertex shader moves each vertex by the same rule on each axis: a point left of the
centre stays at its distance from the left edge, divided by the scale; a point right of it
stays at its distance from the right edge; a point inside is mapped linearly between the two.
If the corners would overlap, the sprite scales normally.

## Vanilla movies

`openskycli swf sweep` decodes every tag in every movie and prints the counts.
`openskycli swf render-sweep` renders frame 1 of each movie. `openskycli swf action-sweep`
counts the bytecode. See [CLI](../tools/cli.md). Their logs and captures go to `.logs/` only,
because a rendered vanilla movie contains game art.
