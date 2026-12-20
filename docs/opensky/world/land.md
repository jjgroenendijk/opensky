---
type: Subsystem
title: Terrain records (LAND, LTEX, TXST)
description: How OpenSky reads LAND, LTEX, and TXST records and chooses terrain textures, materials, and specular power.
tags: [format, plugin, records, terrain, land]
---

# Terrain records (LAND, LTEX, TXST)

The byte layouts are on [the Skyrim page](../../skyrim/formats/land.md). This page holds what
OpenSky does when it reads them.

## LAND

OpenSky drops a field group whose `DATA` bit is clear when it loads the cell, as the game does.

OpenSky resolves a null `LTEX` to `LDirt02`, for the texture, the grass, and the ground
material.

A quadrant may have no `BTXT` at all and only `ATXT` layers. OpenSky draws the default ground
texture under such a quadrant, as for a null `LTEX`, and uses its ground material. This is
UNCONFIRMED against the game, but the layers there blend into dirt and snow, not into a blank
surface.

OpenSky does not read `MPCD`.

## LTEX

For footsteps, OpenSky takes the texture with the most weight at a vertex and uses its
material. See [material types](../physics/material-type.md).

OpenSky's terrain uses `INAM` for the [snow ground](terrain.md#snow-ground) shading,
and `SNAM` as the specular power of the base texture and the first five layers of a quadrant. A
sixth or later layer gets the default power of 30.

## TXST

Texture paths go through the [VFS](../core/vfs.md). The decoder also reads the fields that terrain does
not need: `TX02` to `TX07`, `DODT`, and `DNAM`.
