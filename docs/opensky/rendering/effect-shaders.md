---
type: Subsystem
title: Effect shader records in OpenSky
description: How OpenSky reads EFSH records and draws effect shaders.
tags: [format, plugin, magic, rendering]
---

# Effect shader records in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/effect-shaders.md).

OpenSky reads `DATA` members until the bytes end and keeps the size. A `DATA` size that is not a
multiple of 4 is tallied. OpenSky treats a `DATA` too short to hold the flag word W as W = 0.

For a weapon enchantment, OpenSky marks each held weapon model and keeps each shape's place in
its model, which is the depth-first order.

A fill or palette texture that does not load draws as white. Membrane
particles draw with the blend table: the source and destination pairs (5, 2), (2, 2), and (9, 1)
give additive, additive-one, and multiply blending, and any other pair gives alpha blending. The
holes texture cuts membranes on the player and on actors, up to four holes textures a frame.
