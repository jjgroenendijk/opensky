---
type: Subsystem
title: Local map
description: How OpenSky draws the local map, its zoom input, and its fog.
tags: [engine, ui, menu, map]
---

# Local map

The game's local map is on [the Skyrim page](../../skyrim/ui/local-map.md).

OpenSky's local map uses the game's camera over the game's bounds. The view draws no shadows
and no distance fog.

- The view turns by the `NorthMarker` reference's heading, indoors and in a world with fixed
  dimensions, reading the loaded cells each time the local view shows. Pan input moves along the
  turned view.
- A wheel event zooms by 0.1 of the zoom range, and a held trigger by 0.03 a frame: the right
  trigger in, the left out. A trigger counts as fully pulled. A trackpad's 10 points count as
  one wheel event.
- The bounds are measured in the streamer, for each new interior and each new centre cell. Cells
  load one after another, so an exterior is measured once its whole grid is in.
- A collision body counts as fixed when it has no mass or belongs to a static, and does not lie on
  the animated layer.
- No reference fades by distance in this view, because the eye is far above all of them.
- Only land and statics draw; actors, effects, grass, and the sky do not. A moved object that
  is a static still draws.
- After the scene, the image pass above draws the grey shading, the edge lines, the fog, and
  the vignette. OpenSky draws the image over black, because no movie layer lies under the
  scene, so the result is the grey value times the alpha.
- The fog keeps the game's squares, units, reveal radius, and fully seen mark, in the
  `localMapFog` component on the player, saved in the `FOGS` chunk. The check runs indoors too.
  The fog grid is the game's vertex mesh, drawn as a texture that the image pass samples with
  linear filtering. Indoors, each vertex counts the 4 squares nearest to it.

`openskycli game input scroll <steps>` zooms the open map, and `game state menu` shows the
local view's `centre`, `width`, `zoom`, and `northDegrees`.
