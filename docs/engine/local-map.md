---
type: Subsystem
title: Local map
description: The local map's camera, zoom, and north, its grey look and fog, and how OpenSky
  draws it.
tags: [engine, ui, menu, map]
---

# Local map

The local map is the map menu's close view of the loaded area. The world map, the markers,
and fast travel are on the [world map](world-map.md) page.

The local map looks straight down without perspective: an orthographic camera, where an
object keeps its size at every height. It shows the bounds, the box around every collision
object of the loaded area. Outdoors that is the loaded grid, `uGridsToLoad` 5, about 5 by 5
cells. Indoors it is the interior's box, grown by 2000 units on each horizontal side. The
view turns by the z rotation, as it is, of the `NorthMarker` reference (`STAT` 0x000003) in the
player's cell, read once when the local view shows. Outdoors a world reads a marker only when it
has fixed dimensions (`WRLD DATA 0x40`). In every other world, Tamriel included, north is up.
Without a marker the turn is 0.

The view's width `W` follows the zoom `t`, from 0 to 1:

`W = fMapLocalMinFrustumWidth + (1 - t) * max(Wb - fMapLocalMinFrustumWidth, 0)`

`Wb` is the bounds' width across the turned view. The view's height is always `W * 0.5625`,
whatever the screen's shape. Each time the local map shows, the view centres on the player,
or on the reference the map was opened for, and the zoom resets to `t = 0.5`. A wheel event adds
`fMapLocalMouseZoomSpeed` to `t`, however many notches it carries. A held trigger adds
`fMapLocalGamepadZoomSpeed` times its value each frame, so its speed depends on the frame rate. On
each axis, the centre stays within `max(half the bounds - half the view, 0)` of the bounds' centre.
Pan input is scaled by `W / fMapLocalMinFrustumWidth` and turned with the map.

Example: outdoors the bounds are about 20480 units wide. The map opens 4000 + 0.5 * 16480 =
12240 units wide. Zoomed fully in it is 4000 wide.

The camera sits `fMapLocalHeight` above the bounds' top, plus 100. Indoors the height is
added twice: top + 80100. The near plane is 100 and the far plane reaches the bounds'
bottom. So no floor is cut away: an interior shows every floor, one over another. Only land,
statics, and the room groups are drawn; actors, markers, and moved objects are not. Ceilings
likely do not hide the view because their meshes are one-sided.

| Setting | Default | Meaning |
| --- | --- | --- |
| `fMapLocalMinFrustumWidth` | 4000 | Width at full zoom |
| `fMapLocalHeight` | 40000 | Camera height above the bounds' top |
| `fMapLocalMouseZoomSpeed`, `fMapLocalGamepadZoomSpeed` | 0.1, 0.03 | Zoom per wheel event, and per frame of a full trigger |
| `fMapLocalMousePanSpeed`, `fMapLocalGamepadPanSpeed` | 20, 100 | Pan speed |
| `fMapLocalCursorPanSpeed` | 2000 | Pan speed at the screen edge |
| `fMapLocalMarkerSelectionDist` | 0.03 | Marker selection distance, a share of the view |

The game draws the local map live, each frame it shows, in three passes into an offscreen
image: the scene, the fog, and a local map image pass. That pass makes the look:

- Brightness `lum = 0.3R + 0.59G + 0.11B`; the colour is `1.04 * lum` on all channels, so
  grey.
- Edges from a 3 by 3 Sobel filter, a filter that finds sharp changes in brightness. The
  channel weights are R 0.5, G 0.25, B 1 on the corner samples and R 1, G 0.5, B 2 on the
  side samples. The squared gradient is multiplied by 4; the edge value is 1.75 times its
  sum over the channels.
- Alpha is `(lum + edge) * (1 - scene alpha) * vignette`, with the vignette
  `(1 - |2u - 1|^5) * (1 - |2v - 1|^5)` over the image's `u` and `v` from 0 to 1.

So the image is grey lines and shading over the movie. The movie reports the map's rectangle
through `SetLocalMapExtents`.

## Fog

Fog squares are 256 units. Each unit holds 16 by 16 squares, one bit each. Outdoors the unit
is a cell. Indoors it is a 4096-unit block offset by 2048: block `i` covers x from
`4096i + 2048` to `4096i + 6144`, and the same for y. Interior blocks are made when needed;
their indices run from -128 to 127.

A square is revealed when the player comes within `fSeenDataUpdateRadius` (1024) of the
square's minimum x, y corner. The check runs only when the player's position, snapped to the
256-unit grid, changes. It checks the player's cell or block and the neighbours whose edge
lies within 1024 units, at most 4. Indoors with a turned north, it checks all 3 by 3 blocks
around the player. Once an exterior cell has `iNumBitsForFullySeen` (248) squares revealed,
the game drops its squares and marks the cell fully seen. Interior blocks never get this
mark.

The fog is drawn as a mesh over the map: 16 by 16 vertices per loaded exterior cell, and 32
by 32 vertices over an interior's whole bounds. Each vertex is white, with alpha
`1 - 0.25 * n`, where `n` counts the revealed squares among the 4 that touch it. So the fog's
edge is smooth and does not follow the squares. The console command `ToggleFogOfWar` turns
the fog off and on.

## OpenSky's local map

OpenSky's local map uses the camera above over the box around the loaded cells' drawn objects,
rather than their collision. Its eye sits 1000 units above the bounds' top: without
perspective the height changes nothing in the image, and a low eye keeps the scene inside the
renderer's depth range. The view draws no shadows and no distance fog.

- The view turns by the `NorthMarker` reference's heading, indoors and in a world with fixed
  dimensions, reading the loaded cells each time the local view shows. Pan input moves along the
  turned view.
- A wheel event zooms by 0.1 of the zoom range, and a held trigger by 0.03 a frame: the right
  trigger in, the left out. A trigger counts as fully pulled. A trackpad's 10 points count as
  one wheel event.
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
