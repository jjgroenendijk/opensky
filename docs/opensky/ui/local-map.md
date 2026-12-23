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
- The bounds are measured in the streamer, at the start of its update. A grid that loads from
  nothing, as after a teleport, is measured once it is whole, because the game shows a loading
  screen until then. After a border is crossed, the cells that are in count.
- The collision build decides which bodies are fixed, and the ready collision model keeps the mesh's
  Havok flag for it.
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

The movie shows the [title](../../skyrim/ui/local-map.md#title) over the map. OpenSky reads it from
the player's cell each frame and calls `LocalMapMenu.SetTitle(name, cleared)` and `Show(true)` when
it changes. The location is the one that [conditions and music](../world/locations.md#cell-link) use.
The clip's own panel and picture stay hidden, because the renderer draws the map under the movie.

## Door markers

OpenSky lists the doors once, when the local map opens. The list covers the cells that are loaded at
that moment. The doors stand in the movie's marker list after the map markers. The door nearest
the cursor is selected when it is in reach, and the movie shows its name. The map's rectangle is the
whole view in OpenSky, so the reach counts in shares of the view. The location markers stay in the
movie's list with no place, so they do not show. A press on a door does nothing.

A cell build finds an interior's hide planes among its enabled references.

`openskycli game input scroll <steps>` zooms the open map, and `game state menu` shows the
local view's `centre`, `width`, `zoom`, `northDegrees`, and the names of its `doors`.
