---
type: Subsystem
title: Distant LOD files
description: How OpenSky reads lodsettings, terrain BTR, object BTO, and tree LST and BTT files.
tags: [format, lod, terrain, tree, nif, rendering]
---

# Distant LOD files

The layouts of these files are on [the Skyrim page](../../skyrim/formats/lod.md). See
[distant LOD](distant-lod.md) for how OpenSky draws them, and
[visibility data](distant-lod.md#visibility-data) for how the cell `TVDT` numbering is used.

OpenSky checks every count and range. `openskycli lod --worldspace Tamriel` parses every LOD
file of a worldspace.

## Terrain and objects

OpenSky moves terrain vertices by `(x * 4096, y * 4096, 0)`. It does not move object vertices.

OpenSky splits a shape with large references into one mesh per segment that holds triangles,
so the [large-reference ring](distant-lod.md#large-references) can hide one cell. Other
`BSSubIndexTriShape` blocks draw whole. `openskycli nif <key>` prints each segment's triangles
and the cells its bounds cover.

## Trees

OpenSky rejects impossible counts, sizes or transforms that are not finite or not valid,
duplicate LST indices, BTT type indices not in the LST, and extra bytes at the end. Only
finite, ordered atlas UV bounds are required.

OpenSky builds the billboard planes from the LST size and UVs, uses an alpha test on the atlas,
and places them with the BTT data.
