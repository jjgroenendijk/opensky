---
type: Game Behaviour
title: Local map
description: The local map's title, camera, zoom, and north, its grey look, its door markers and how one is selected, and its fog of war.
tags: [engine, ui, menu, map]
---

# Local map

The local map is the map menu's close view of the loaded area. The world map, the markers,
and fast travel are on the [world map](world-map.md) page.

The local map looks straight down without perspective: an orthographic camera, where an
object keeps its size at every height. It shows the bounds of the loaded area:

- Outdoors, the box around the land of the loaded grid, `uGridsToLoad` 5, about 5 by 5 cells.
  Buildings, rocks, and trees do not count. All four quarters of a cell's land count, also a quarter
  that the `XCLC` flags hide.
- Indoors, the box around every [fixed](../formats/nif-rigid-body.md#fixed-keyframed-or-moving)
  collision body on any layer, grown by 2000 units on each horizontal side. Statics, furniture,
  containers, and activators count when their bodies are fixed. Actors, bodies that move or are
  animated, trap bodies, trigger volumes, water, and disabled references do not.
- In a world with the "no landscape" flag (`WRLD DATA` 0x10), the box around every fixed body of the
  loaded area, with no growth.

An invisible wall is a placed collision marker (`STAT` 0x000021) with an `XPRM` shape. It has a
fixed body and counts on every layer, also one that stops only the camera or projectiles. Its layer
is the one `XTRI` names, or 3 (transparent) without `XTRI`. An activator with an `XPRM` is a
trigger volume and never counts.

The bounds are measured once for each new interior and for each new centre cell of the grid. The check
runs at the start of an update, before that update moves the grid. So after a border is crossed, the
measure comes in the next update, from the cells whose land is there at that moment. A cell that
finishes later does not change the box, and neither does a reference enabled or moved later. When
nothing can be measured yet, the old box stays and the next update tries again.

The view turns by the z rotation, as it is, of the `NorthMarker` reference (`STAT` 0x000003) in the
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

The camera sits `fMapLocalHeight` above the bounds' top, plus 100. In an interior cell the height
is added twice: top + 80100. A world without landscape adds it once. The near plane is 100 and the
far plane reaches the bounds' bottom. So no floor is cut away: an interior shows every floor, one
over another. Only land, statics, and the room groups are drawn; actors, markers, and moved objects
are not. Ceilings likely do not hide the view because their meshes are one-sided. The distance fade
of objects is off while the map menu is open, so each object is drawn whole. In a world with fixed
dimensions (`WRLD DATA` 0x40) the land is left out.

| Setting | Default | Meaning |
| --- | --- | --- |
| `fMapLocalMinFrustumWidth` | 4000 | Width at full zoom |
| `fMapLocalHeight` | 40000 | Camera height above the bounds' top |
| `fMapLocalMouseZoomSpeed`, `fMapLocalGamepadZoomSpeed` | 0.1, 0.03 | Zoom per wheel event, and per frame of a full trigger |
| `fMapLocalMousePanSpeed`, `fMapLocalGamepadPanSpeed` | 20, 100 | Pan speed |
| `fMapLocalCursorPanSpeed` | 2000 | Pan speed at the screen edge |
| `fMapLocalMarkerSelectionDist` | 0.03 | Limit on the squared distance to the cursor ([selecting a marker](#selecting-a-marker)) |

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

## Title

| Where the player is | Title |
| --- | --- |
| Indoors | The cell's name |
| Outdoors, in a cell with a location | The location's name |
| Outdoors, in a cell without a location | The world's name, such as "Skyrim" |

The region's name is never the title, and neither is "Wilderness".

A cell's location is the location of its encounter zone, else its own location, else, outdoors, the
world's location. `GetInCurrentLoc` and the [music](../audio/music.md) use the same choice.
`GetInCurrentLoc` is also true when that location is a child, at any depth, of the one asked for.

A location without a name gives an empty title. The world's name is not tried after it, and "Cleared"
can still show beside it.

"Cleared", the text of `sCleared`, is a second value beside the title. It shows when the cell has a
location, that location has the keyword `LocTypeClearable`, and the location was ever cleared. So it
stays after the bosses respawn ([cleared locations](../quests/cleared-locations.md)). A map marker's
label uses the same keyword and mark, with the location at the marker.

Example: outside a cleared bandit camp the title is the camp's name with "Cleared". In the plain
next to it, in a cell with no location, the title is "Skyrim" alone.

## Door markers

Indoors the map lists the doors of the player's cell. Outdoors it lists the doors of every cell of the
loaded grid. A door shows when all of these hold:

- Its base is a `DOOR`, other than the built-in marker door 0x000004.
- It is not disabled and not deleted.
- It has an `XTEL`, or its base lists random destinations (`TNAM`).
- At least one of the four fog points around it is seen. The points are the corners of the
  256-unit [fog](#fog) square that the door stands in, indoors and outdoors. The corners lie on
  multiples of 256. A point in a fog block that does not exist counts as not seen.
- Indoors, it does not stand under a hide plane ([below](#hide-planes)).
- It lies inside the bounds and inside the view.

Locked doors and automatic doors show too. The marker is icon type 61 of the map movie. It stands at
the door itself, not at the far door, and its label is the
[load door name](../world/doors.md#load-doors). A door with a random destination and no `XTEL` has no
name. When a quest target points at the same door, icon 63 replaces the door icon.

Example: a door at x 300, y −10 stands in the square from 256 to 512 and from −256 to 0. Its four
points are (256, −256), (512, −256), (256, 0), and (512, 0).

### Hide planes

A hide plane hides door markers in a part of an interior. It is a placed reference to the default
object `LMHP`, which is `BlackPlane01` (`0x0F13C4`). Level designers placed each one; the game makes
none itself.

- The plane is a flat square with sides of 512 units × the reference's scale. Its centre is the
  reference's place, and it turns with the reference.
- A door inside the square gets no marker. The heights of the door and the plane do not count.
- Only enabled references in interiors count.

## Selecting a marker

The local map shows doors, quest targets, and the custom destination. It shows no location markers.

The cursor selects the nearest marker within reach, while it is inside the map's rectangle. The
places of the cursor and the marker are shares from 0 to 1: x of the rectangle's width, and y of its
height.

`dx² + dy² < 0.03`

The limit 0.03 counts for the squared distance, so the reach is √0.03, about 0.173. That is 17.3 %
of the width sideways and 17.3 % of the height up or down, an ellipse on the screen. For a quest
target outside the view, its place at the edge counts.

Example: the rectangle is 1000 by 562 pixels. A marker 170 pixels to the side of the cursor is
selected. A marker 100 pixels above it is not, because the reach there is about 97 pixels.

The selection only shows the marker's label. A press on a marker or on empty ground does nothing: no
fast travel, no message, and no custom marker. A held press inside the rectangle drags the map.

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
