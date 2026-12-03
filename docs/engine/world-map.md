---
type: Subsystem
title: World map, local map, and fast travel
description: Map marker discovery, the world map camera, quest targets, the local map fog,
  and how fast travel decides and moves.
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
   or when the top worldspace has the fixed dimensions flag (`WRLD DATA 0x40`).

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
degrees, the Tamriel values. The view is the live world drawn from the map camera; the
game's own map uses a separate LOD render. Inside an interior no land is loaded, so OpenSky's
world map there shows the markers over an empty view.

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
([save chunks](../formats/opensky-save-world-chunks.md#pmrk-custom-map-marker)). A marker placed
in another worldspace, such as Solstheim, stays hidden on the Tamriel map.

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

An exterior local map shows the 5 by 5 loaded cells around the player from above. An
interior shows every floor; the game cuts the view above the player's floor. Fog is an 8 by
8 grid per cell, one bit per square, kept in the `localMapFog` component on the player.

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
