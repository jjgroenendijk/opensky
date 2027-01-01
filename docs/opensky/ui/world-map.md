---
type: Subsystem
title: World map, local map, and fast travel
description: How OpenSky stores map marker state, draws the world map and its sky, handles zoom and the custom marker, times fast travel, and drives the map movie.
tags: [engine, ui, menu, map]
---

# World map, local map, and fast travel

The game's rules are on [the Skyrim page](../../skyrim/ui/world-map.md).

## Map markers

Each marker keeps a `mapMarker` world-state component with three flags: visible, discovered,
and can travel to. Without a component the `FNAM` flags apply.

## Compass

The [game's rules](../../skyrim/ui/compass-markers.md) say which markers the compass shows. OpenSky
reads the map markers near the player every 15 frames, and each time the player has moved 128 units.
The HUD makes the list of markers again in each frame, and gives it to the movie when it changed.
`game state menu` shows the list as `hud.compassMarkers`, and the floating quest markers as
`hud.floatingMarkers`.

## World map

OpenSky's view is the live world drawn from the map camera, over the world's locked-level land
LOD. The map world's LOD loads when the map opens, also from an interior, so land shows
everywhere on the map.

While the world map camera is in use, OpenSky saves the weather state, forces `WorldMapWeather`
at once, and uses the full sky mode, also indoors. The sky then takes the weather's light, fog,
and image space in place of the cell's. The sun disc, the sun glare, and tree LOD are hidden.
When the map camera ends, the saved weather state comes back, with its running transition.
`game state menu` shows the override as `map.showsWorldMapSky`.

While the map is drawn, OpenSky turns distant (LOD) water off for the streamed worldspace while
the world map camera is in use, and `game state menu` shows it as `map.hidesDistantWater`.

The map clouds load when the player is first in a cell, also indoors. The renderer keeps the model
until a worldspace with another cloud model replaces it, and adds it to its draw lists only while
the world map camera is in use. The renderer owns the clouds' clock. It reads real time, because the
world's animation time stops while the map pauses the game. `game state menu` shows
`map.cloudModel`, `map.cloudsLoaded`, and `map.cloudSeconds`.

The map selects the visible marker nearest the cursor, which starts in the middle of the view.

### Camera

The camera keeps the place the map opened on, its zoom value, its turn, and the smoothed land
height. Every input waits for the next frame, which applies the zoom, the turn, the pan, and then
the land height, with the real time since the last frame. A box over the map drops the inputs that
wait.

- The land height is the highest triangle of the locked LOD's terrain blocks under the camera.
  OpenSky reads the triangles once, when the map LOD is built. Before that, and past the blocks, it
  takes the loaded land, but only in the map's own worldspace. With neither, the height stays.
- The map shows the system cursor, which pans at the edge of the view and clicks the movie's
  buttons. The edge is the inner edge of the
  [safe zone](../../skyrim/ui/as2-display-runtime.md#stage), 15 stage pixels inside the view.
- While the right button is held the cursor stays in the middle and the mouse turns the map.
- The turn speeds are the game's at its default sensitivities, scaled by the Look Sensitivity
  setting. A stick keeps the dead zone and the response curve it has in the world.
- The left stick moves the cursor, after the dead zone it has in the world, and the system cursor
  follows it. On the local map the stick pans like the held movement keys, and the D-pad does so on
  both maps.

`input look` turns the open world map, `input scroll` zooms it, and `input point` moves its cursor.
`state menu` shows the camera as `map.worldView`.

## Quest targets

The targets are found again every 15 frames.

## Custom marker

The custom marker is kept in the `playerSetMapMarker` component on the player, with the editor ID
of the map worldspace, and saved in the `PMRK` chunk
([save chunks](../formats/save-player-chunks.md)).

The install's `controlmap.txt` binds `PlacePlayerMarker` in its `Map Menu` context to P (scan
code `0x19`). Outside a menu P is Quick Magic, so OpenSky reads the map's key only while a
menu is open. The key aims at the cursor:

- A location marker within 5% of the camera height from the cursor's place on the map is aimed
  at, and the custom marker goes on it. Anything else puts it on the ground under the cursor.
- With a marker already placed, the key asks `sMoveMarkerQuestion` with `sMoveMarker`,
  `sRemoveMarker`, and `sLeaveMarker`. Move It goes on to the next step.
- On a location the player has not discovered, it asks `sPlaceMarkerUndiscovered` with
  `sYesText` and `sNoText`. Fast travel to such a location asks the same question instead
  of refusing, and Yes places the marker there.
- Otherwise the marker is placed at once. The map's result line starts with `sPlaceMarker`,
  "Place Marker".

The 5% aim and the order of the two questions are OpenSky's choice
([unverified values](../unverified-values.md)).

## Local map

The local map, its fog, and OpenSky's local map have their own page: [local map](local-map.md).

## Fast travel

A travel autosave follows when the player's setting asks for one.

The formula was fitted to the Elder Scrolls wiki table "Fast Travel (Skyrim)", which lists
game hours between towns, measured in light armor and rounded to half hours.
`FastTravelTimeRealDataTests` (run with `make test PLAN=RealData`) measures the marker distances on
the install. A city without a marker of its own name is timed from its stables, and
Solitude is left out because nothing there sits beside its gate. The best-fit speed over the
36 measured routes is 80.7 units per second, within 1% of 80.1. With 80.1, the mean ratio
of OpenSky time to the table is 1.00; the test allows 5% for the mean and 20% for each
route. The worst route is Riverwood to Whiterun, 3 hours in the table and 2.4 in OpenSky. Results
are in
`.logs/fast-travel-time/routes.tsv`. For example, Riverwood to Winterhold is 171746 units:
the table says 12 hours, and OpenSky gives 11.9.

OpenSky's choice: with no movement type for the walk, fast travel takes 80 units per second.

## Map movie

The movie reports a press outside its button bar with `ClickCallback`. When the selected marker is
aimed at, OpenSky answers with `ClickSelectedMarker`, and the movie calls `MarkerClick`, which
travels there. Enter travels to the selected marker from anywhere. OpenSky writes that
marker's name through `MarkerDescriptionObj.SetDescription`, with `sCleared` as a line under it when
the marker's location (`LCTN` `MNAM`) has the clearable keyword and was cleared once.
