---
type: Subsystem
title: World map, local map, and fast travel
description: Map marker discovery, the world map camera, quest targets, and how fast travel
  decides and moves.
tags: [engine, ui, menu, map]
---

# World map, local map, and fast travel

## Map markers

Map markers are `REFR` records with marker data (`XMRK`, `FNAM`, `FULL`, `TNAM`) in a
worldspace's persistent cell ([placed references](../formats/placed-references.md)). Each
marker keeps a `mapMarker` world-state component with three flags: visible, discovered,
and can travel to. Without a component the `FNAM` flags apply.

| GMST | Value in Skyrim.esm | Use |
| --- | --- | --- |
| `iMapMarkerRevealDistance` | 1000 | Closer than this discovers a marker |
| `iMapMarkerVisibleDistance` | 12500 | Closer than this shows an unknown marker on the compass |
| `fHUDCompassLocationMaxDist` | 20000 | Closer than this shows a known marker on the compass |
| `iMapMarkerFadeStartDistance` | 10000 | A compass marker fades out up to this distance |

Discovery runs each time the player has moved 128 units. It gives no level experience:
UESP "Skyrim:Leveling" (<https://en.uesp.net/wiki/Skyrim:Leveling>) gives level experience
only for skill increases, so `iXPRewardDiscoverMapMarker` is a Fallout leftover. A discovered
marker is visible and a travel target, and the HUD names it. `ObjectReference.AddToMap` shows a
marker and makes it a travel target only when asked.

## Compass

Each discovery step also sends the named markers near the player to the HUD compass. A known
marker (visible or discovered) shows as a location; an unknown one shows as undiscovered. The
opacity is `50 + 50 * (1 - min(d^2 / fade^2, 1))`, with `d` the distance and `fade`
`iMapMarkerFadeStartDistance`: 100 at the player and 50 at the fade distance and past it.

## World map

The map menu always builds the world map first. When it has loaded, the menu switches to the
local map when the map was opened for the player and the player stands in an interior. Outdoors
it also switches when the local map was showing at the last close, by Cancel or by a fast
travel. The map's local map control and the movie's toggle button flip between the two views
each time, from any cell, once the world map has loaded. Opened for one reference, such as
"Show on map", the map shows the local map when that reference stands in the player's own
interior, and the world map otherwise.

The world map's worldspace is picked once, when the menu is made:

1. Outdoors, the player's worldspace. Indoors, the worldspace of the last exterior cell the
   player was in. The game keeps that worldspace on the player and saves it.
2. Then its parent (`WNAM`), up to the top one. WhiterunWorld, Blackreach, and
   DLC01SoulCairn all give Tamriel.
3. A map setting, Tamriel by default, replaces it when no last exterior worldspace is known,
   when the top worldspace has the fixed dimensions flag (`WRLD DATA 0x40`), or when it has no
   map data.

While the map is open indoors, that worldspace counts as the world's current one. No route and
no location of the interior is used to pick it.

### The player marker

The player marker, "Current Location", stands at the first of these that exists:

1. The position the player had just before they last moved from an exterior cell into an
   interior, by a load door, a script, or the console. It is converted into the parent map's
   coordinates with the left worldspace's `ONAM` scale and offset, and saved in the save.
   Walking out again does not change it, and it is not updated each frame.
2. Only when none was ever recorded: a route from the player to the point (0, 0, 0) of the map
   worldspace, over the navmesh route map and then the doors, with locks costing nothing more
   in the door search ([objective targets](../formats/quest-records.md#objective-targets)).
   The marker goes to the arrival point of the last door of the route whose far side is the
   map worldspace: where the player would appear on walking out.
3. Neither: no player marker. The camera then starts at the centre of the map bounds, from the
   `MNAM` cells, and the Current Location control does nothing.

The camera starts on the player marker. Opened for a reference in an exterior, it starts on
that reference instead; for one in an interior, on the player marker. The Current Location
control moves the camera back to the player marker over 0.5 s. Map markers, quest markers,
and the custom marker show indoors as they do outside, from the last exterior worldspace's
list.

Example: the player walks from WhiterunWorld into Breezehome. The game records the position
at the door step and WhiterunWorld. The map opens on Breezehome's local map. The toggle shows
the Tamriel world map, with the player marker and the camera at that door step.

The camera starts above the player and looks down at the worldspace's `MNAM` initial
pitch. It pans inside the map bounds from the `MNAM` north-west and south-east cells, and
zooms between the `MNAM` camera heights. Missing values fall back to 50000, 80000, and 50
degrees, the Tamriel values. The game draws the world map from locked LOD levels:
`uLockedTerrainLOD` 32 and `uLockedObjectMapLOD` 16. So the map needs no loaded land, also from
inside an interior: every worldspace's LOD tree is built when the game data loads.

The drawing switch runs when the camera's opening flight crosses the transition height, not when
the menu opens, and runs back on the way down.

```mermaid
stateDiagram-v2
  [*] --> World
  World --> Map: camera rises past the transition height
  Map --> World: camera falls back, or the menu closes
```

On the way up:

- The map world's LOD goes into a locked mode. Over its whole tree it loads, if needed, and
  shows land blocks at the locked terrain level and object blocks at the locked object level.
  The LOD of the worlds below the map world is hidden, and so is tree LOD.
- In every attached exterior cell and the current interior, the actors, land, statics, dynamic
  objects, portals, and rooms are hidden. Normal water is hidden; the map world's distant water
  draws, except in a small world.
- The whole sky state is saved. The sky goes to the full sky mode, also indoors, and the weather
  is forced at once to the World Map Weather default object, `WorldMapWeather` (`0x0A6858`), when
  it is set. The sun disc and the sun glare are hidden. The time of day does not change, so the
  sky is lit for the current hour. The weather's image space and light replace the cell's.
- Shadows use the outdoor shadow distance, and the depth blur takes the map's values.
- Each frame the map world counts as the current world. The land LOD follows the camera only when
  the player is outdoors in that same world.

On the way down, the sky state comes back (mode, weather, and transition), the image space
override is cleared, held cloud textures are released, the loaded cells' nodes show again, and
tree LOD returns. The locked-level blocks are hidden but stay loaded, and the normal blocks show
again.

OpenSky's view is the live world drawn from the map camera, over the world's locked-level land
LOD. The map world's LOD loads when the map opens, also from an interior, so land shows
everywhere on the map.

While the world map camera is in use, OpenSky saves the weather state, forces `WorldMapWeather`
at once, and uses the full sky mode, also indoors. The sky then takes the weather's light, fog,
and image space in place of the cell's. The sun disc, the sun glare, and tree LOD are hidden.
When the map camera ends, the saved weather state comes back, with its running transition.
`game state menu` shows the override as `map.showsWorldMapSky`.

While the map is drawn, distant (LOD) water is off for a worldspace with the small world flag
(`WRLD DATA 0x01`), as for an interior. This is the flag's only reader. OpenSky turns it off for
the streamed worldspace while the world map camera is in use, and `game state menu` shows it as
`map.hidesDistantWater`.

### Zoom

The world map camera keeps a zoom value `t` from 0 to 1. Each opening sets it to 0.25. The
camera height is linear in `t`:

`height = MNAM min height + t * (MNAM max height - MNAM min height) + ground`

- `ground` follows the land straight under the camera: the first hit of a ray cast down onto
  the LOD land, else the land height. Each frame it moves `clamp(4 * dt, 0, 1)` of the way to the
  new reading, with `dt` the frame time capped at 0.033 s. When it changes, `t` changes the
  other way, so the camera keeps its height. `t` does not go below 0, and it goes above 1 only
  through this.
- Each frame the zoom inputs are added up, and `t` drops by the sum times `fMapWorldZoomSpeed`.
  Zoom In counts as positive. Each input is already scaled by the real frame time, which runs
  while the game is paused:
  - A mouse wheel event counts 1 times the map's mouse zoom multiplier, 2, however many notches
    it carries. One event moves `t` by 4 times the frame time, about 0.067 at 60 frames a second.
  - A held trigger counts its value, 0 to 1, every frame. A full pull moves `t` by 2 a second.
- Zoom moves the camera straight up and down and never changes the pitch. The camera's x and y
  offset is fixed at the opening, so the point under the screen centre drifts while zooming.
- At either end the zoom stops. Zooming never switches to the local map; only the local map
  key does.
- Pan speed goes linearly from `fMapWorldMinPanSpeed` to `fMapWorldMaxPanSpeed` as `t` goes from
  0 to 1.
- The pitch moves softly within 30 degrees of the `MNAM` initial pitch, half of the range from
  `fMapWorldMinPitch` to `fMapWorldMaxPitch`. A look step that moves further out is scaled by
  `1 - |offset| / 30`, in degrees. The yaw has a soft limit of 40 degrees each way, half of
  `fMapWorldYawRange`.

OpenSky keeps `t` and the linear height, starting at 0.25. Its camera does not follow the ground,
and its pitch has hard limits of 20 and 90 degrees rather than the soft limit. A wheel event has
no frame time, so it moves `t` as at 60 frames a second; the gamepad uses its own frame time.
A trigger counts as fully pulled.

The install's control map binds the map's Zoom In to the right trigger and the wheel up, and
Zoom Out to the left trigger and the wheel down, on the world map and the local map. No key
zooms, and the bindings cannot be changed. A trigger reads `(raw - 12.75) / (255 - 12.75)` from
its raw value 0 to 255, and 0 below 12.75.
Behaviour described from `SkyrimSE.exe` (SHA-256 `846efccf…402f`), through a clean-room read.

### Map clouds

The world map draws a cloud model over the land. It comes from the map's worldspace, the first
that exists of:

1. the parent's `MODL`, when the worldspace uses the parent's map data (`PNAM` `0x04`);
2. the worldspace's own `MODL`;
3. `Meshes\Sky\SkyrimWorldMapCloudBank.nif`.

Only `DLC2SolstheimWorld` has its own `MODL` in vanilla. The game loads the model in the
background when the player enters an exterior worldspace, unless it already holds one, and
releases it when the worldspace changes. It is drawn only while the map is open, at the world
origin (0, 0, 0), at full opacity. It moves only by the animations inside the model. Their time
is a timer in seconds that runs while the map is open. The clouds do not fade with the camera
height and do not change with the weather. OpenSky does not draw the map clouds yet.

The world map's `[MapMenu]` settings, with their defaults:

| Setting | Default | Meaning |
| --- | --- | --- |
| `fMapWorldMinPitch`, `fMapWorldMaxPitch` | 15, 75 | Half their range, 30 degrees, is the soft pitch limit around the `MNAM` initial pitch |
| `fMapWorldYawRange` | 80 | Half of it, 40 degrees each way, is the soft yaw limit |
| `fMapMenuNearClipPlane` | 128 | Near plane |
| `fMapWorldZoomSpeed` | 2 | Zoom value `t` per second of full input ([zoom](#zoom)) |
| `fMapWorldMinPanSpeed`, `fMapWorldMaxPanSpeed` | 60000, 75000 | Pan speed range |
| `fMapWorldTransitionHeight` | 10000 | The camera height in the opening and closing flight where the world map drawing (map sky, LOD, depth blur) turns on or off |
| `fMapTransitionSpeed` | 0.75 | Length of that flight, in seconds |
| `fWorldMapFocalDepth` | 45000 | Focal depth |
| `sMapWorldDefaultWorldSpace` | Tamriel | The fallback worldspace above |

The map selects the visible marker nearest its center, like the game's cursor.

## Quest targets

The targets come from the displayed, unfinished objectives of every tracked quest
([quest tracking](quest-tracking.md)). A misc quest's targets also need the
[misc switch](quest-tracking.md#the-misc-switch) on. Each objective `QSTA` target names an alias;
the alias's reference gives the place. A reference held in a container follows the holder, up
to 8 holders deep. An actor's place is where it stands now, and a moved object's place is
where it was moved to, not where the plugin placed it.

The targets are found again every 15 frames. They show on the map and as quest markers on the
HUD compass. "Show on map" in the journal opens the world map centred on the chosen
objective's first target.

Each target's conditions (the `CTDA` records after `QSTA`) must pass, or the target is
hidden. They run with the target's reference as the subject, the player as the Target
run-on, and the objective's quest as the alias quest. The subject is the target because the
most common check in `Skyrim.esm` is `GetDead` on the subject, on 155 targets. An example
with two targets is `MQ105Ustengrav` objective 20: one target needs `GetStage MQ105 < 10`
and the other `GetStage MQ105 >= 10`, so only one shows at a time.

## Custom marker

The player can place one marker of their own on the world map. The game calls it
`sPlayerSetMarkerName`, "Custom Destination". It is kept in the `playerSetMapMarker` component
on the player, with the editor ID of the map worldspace, and saved in the `PMRK` chunk
([save chunks](../formats/opensky-save-player-chunks.md)). A marker placed in another worldspace,
such as Solstheim, stays hidden on the Tamriel map.

The install's `controlmap.txt` binds `PlacePlayerMarker` in its `Map Menu` context to P (scan
code `0x19`). Outside a menu P is Quick Magic, so OpenSky reads the map's key only while a
menu is open. The key aims at the map centre, because OpenSky keeps the mouse for panning:

- A location marker within 5% of the camera height from the centre is aimed at, and the
  custom marker goes on it. Anything else puts it on the ground under the centre.
- With a marker already placed, the key asks `sMoveMarkerQuestion` with `sMoveMarker`,
  `sRemoveMarker`, and `sLeaveMarker`. Move It goes on to the next step.
- On a location the player has not discovered, it asks `sPlaceMarkerUndiscovered` with
  `sYesText` and `sNoText`. Fast travel to such a location asks the same question instead
  of refusing, and Yes places the marker there.
- Otherwise the marker is placed at once. The map's result line starts with `sPlaceMarker`,
  "Place Marker".

The 5% aim and the order of the two questions are OpenSky's choice
([unverified values](unverified-values.md)).

The map movie also shows the player's own position as the last marker, labelled
`sCurrentLocation` ("Current Location"), on the world map and the local map, as observed in
the game. It is left out when no player marker position is known
([the player marker](#the-player-marker)). Its icon type is 66, `YouAreHereMarker`, and the
engine names that type in the movie's `PlayerLocationMarkerType` so the movie uses its
you-are-here clip.

The map movie draws the marker with its `PlayerSetMarker` icon, number 65 in `IconTypes`,
after the location markers. The HUD compass shows it as `CompassMarkerPlayerSet`, at every
distance, like a quest target.

## Local map

The local map, its fog, and OpenSky's local map have their own page: [local map](local-map.md).

## Fast travel

A click on a location the player has not discovered asks first whether to place the custom
marker there (below). Then fast travel is refused for hostiles near, an alarm, being
overencumbered, taking health damage, a script block (`Game.EnableFastTravel(false)`), being in
the air, a few player states that give the general message, a location that forbids it, and
one more player flag with the general message, checked in that order. The game has no separate
combat check here. When travel is allowed, a yes or no box asks before the trip.

The location rule depends on the cell. In an interior, `CELL DATA` flag 0x04 means "can travel
from here", and without it travel is refused. Only `UnownedCell` and `IvarsteadFellstarFarm`
in the vanilla masters set it, so fast travel is refused in almost every interior. In an
exterior the same flag means "can't travel from here", and after it the worldspace flag
`WRLD DATA 0x02` refuses as well. Both give the location message.
Overencumbered means the carried weight is above the `CarryWeight` actor value. An alarm
means guards pursue the player for a crime. Taking health damage means a harmful effect
lowers health each second, such as poison or fire. The message is the matching
`sNoFastTravel*` GMST string. The health damage refusal has a name outside that pattern:
`sFastTravelNoTravelHealthDamage`, "You can't fast travel while taking health damage."

A player riding a dragon is refused last when the map's markers lie in another worldspace,
such as the Tamriel map seen from inside a walled city: `sTESVDLC2DragonUnableToFlyMessage`,
"Your dragon cannot fast travel right now." UESP "Skyrim:Dragon Riding"
(<https://en.uesp.net/wiki/Skyrim:Dragon_Riding>) says a dragon cannot fast travel to a
different worldspace.

Two natives read this state. `Game.IsFastTravelControlsEnabled()` is false while a script
block from `EnableFastTravel(false)` holds. `ObjectReference.CanFastTravelToMarker()` is true
for a marker that the map shows and that allows fast travel. It does not check combat or
the other refusals, because those belong to the trip, not to the marker.

The trip moves the clock by the walk time:

```text
game seconds = distance / (walk speed * fFastTravelSpeedMult) * TimeScale
```

The distance is the straight line in game units. The walk speed is the `NPC_Default_MT`
forward walk, 80.1 units per second. `fFastTravelSpeedMult` is 1 and `TimeScale` is 20 by
default. A travel autosave follows when the player's setting asks for one.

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

`Interface\map.swf` draws the markers, the date, and the button bar over the 3D map view.
Its root timeline makes `WorldMap`, a `Map.MapMenu`. When the map opens the engine:

1. calls `WorldMap.Init()`, which registers the callbacks, then `SetPlatform` and
   `SetDateString(date)`;
2. calls `SetNumMarkers(n)` and writes `MarkerData` with 3 values per marker: name, icon
   type, undiscovered;
3. calls `CreateMarkers()` until every marker is built. Each call builds 10.

Each frame it writes `MarkerData` with 4 values per marker: shown, x, y, rotation, where x
and y run from 0 to 1 over the stage. Then it calls `RefreshMarkers()` and
`SetSelectedMarker(index)`. The icon type is the marker's `TNAM` value: the movie's
`IconTypes` list has the same 67 names in the same order as the xEdit table.

The movie calls `MarkerClick(index)` when a marker is pressed, which travels there or, on
the custom marker, asks to move or remove it, and
`ToggleMapCallback`, `OpenJournalCallback`, and `CurrentLocationCallback` for its buttons.
OpenSky keeps the mouse for panning, so the cursor does not reach the markers; Enter
travels to the marker nearest the centre, which the movie shows as selected.
