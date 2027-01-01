---
type: Game Behaviour
title: Compass and floating quest markers
description: Which markers the compass lists, how their size and alpha follow the distance, and where the floating quest marker shows.
tags: [game, ui, hud, quests]
---

# Compass and floating quest markers

## Compass markers

The game builds the list again on each HUD update, in this order:

| Order | Kind | Rule | Limit |
| --- | --- | --- | --- |
| 1 | `Quest`, or `QuestDoor` behind a door | The [quest targets](#quest-targets) | 16 |
| 2 | [Locations](#location-markers) | Only outside, nearest first | 15 |
| 3 | `Enemy` | The player's [enemies](#enemy-markers), inside too | 16 |
| 4 | `PlayerSet` | The marker the player put on the map, or the first door on the way to it | 1 |

The list holds at most 48 markers. The reference under the crosshair gets no marker of its own.

Scale and alpha are percentages and follow one curve. With the near value $`n`$, the far value $`f`$,
the distance $`d`$, and $`D`$ = `iMapMarkerFadeStartDistance` (10,000 in `Skyrim.esm`, 7,496 without
it):

```math
f + (n - f) \cdot \left(1 - \frac{\min(d, D)^2}{D^2}\right)
```

| Kind | Scale, near to far | Alpha, near to far |
| --- | --- | --- |
| `Quest`, `QuestDoor` | 150 to 100 | 100 to 90 |
| All others | 130 to 90 | 100 to 40 |

Example: a location 5,000 units away gets scale 120 and alpha 85. These eight numbers are built in.
The distance is three-dimensional, from the player's own position at the feet to the target's own
position. The heading of a marker is also measured from the player's position, seen from above, and
not from the camera. Only the heading of the compass strip is the camera's.

### Location markers

A map marker is listed when it is enabled, in the player's own worldspace, and at most
`fHUDCompassLocationMaxDist` (20,000) units away in three dimensions. Discovered, visible, and
unknown markers have the same limit, and a marker without a name is listed too. Each shows the icon
of its `TNAM` type. A marker that is a travel target has the normal form of the icon; any other, a
visible one included, has the undiscovered form. In the worldspace of Whiterun, the markers of Tamriel
do not show.

Each update tests 10 markers of the worldspace's list, in turn, so a marker that comes into range can
appear a few updates late. A marker already on the compass is tested on every update.

### Enemy markers

Actors fight in combat groups, each with members and targets. The list holds every member of every
group that has the player as a target. It is made again on each update, in group order and in the
order the members joined, and the last member takes the place of one that leaves. The compass takes
the first 16, not the nearest. There is no limit of distance and no test of hostility or detection,
so an ally that joins the fight shows at once. The marker stands at the actor's present position.

An enemy leaves the list when its combat ends, such as by death, a Calm effect, or a yield. All of a
group's markers go when the group drops the player. An actor that flees, or leaves the loaded area,
stays while it is in the group.

## Quest targets

A target is listed when all of these are true. The game tests them on each HUD update:

- The player tracks the quest, and the quest is not completed, failed, or stopped.
- Its objective is displayed, and neither completed nor failed, and the target's own conditions are
  true.
- Its alias holds a reference other than the player. A disabled reference is still listed.
- It is in the player's own space, or the game knows a way to it whose first and last worldspaces
  share one top worldspace.
- For a Miscellaneous quest, the "show miscellaneous targets" switch is on.

`bShowQuestMarkers` = 0 empties the list, so it hides the compass markers and the floating ones. For
a target behind a door, the marked object is the first door on the way.

## The floating quest marker

The HUD movie adds 48 clips `target0` to `target47` to `FloatingQuestMarkerInstance`. Each has the
frames `Quest` and `QuestDoor`. A listed quest target shows one when all of these are true:

- `bShowFloatingQuestMarkers` is on. The game reads it on each update. It hides only these markers
  and never touches the compass.
- The marker point is less than 2,000 units from the player.
- The point is in front of the camera and inside the rectangle from the movie's `TopLeftRefX` and
  `TopLeftRefY` to `BottomRightRefX` and `BottomRightRefY`.

There is no test of the line of sight, so it shows through walls, inside and outside. Combat and the
compass option do not hide it. The movie shows it in the HUD modes `All`, `Favor`, `StealthMode`,
`Swimming`, `HorseMode`, and `WarHorseMode`. A menu sets no alpha of its own for it.

| Target | Marker point |
| --- | --- |
| Actor | The node `BPNN` of the look-at part (`BPND` part type 3) of the race's body part data, then of the head part (type 1). Without a node in the 3D, the position plus 0.9 of the height of the actor's bounds times its scale |
| Any other object | The middle of the bounds of its 3D, or of the bounds in its record without 3D |

No body part record of the shipped plugins has a look-at part, so the head node is used. The game then
adds 64 units for a door that leads somewhere, and 20 for everything else. It projects
the point with the world camera, scales it to the movie's visible rectangle with y down, takes off the
position of `FloatingQuestMarkerInstance` on the stage, and sets the clip's x and y.

The size never changes. The alpha is 100 up to 1,000 units and falls in a straight line to 0 at 2,000.
The distance goes from the player's feet to the marker point, its extra height included. Outside the
rectangle the marker is not drawn, and there is no arrow.
