---
type: Subsystem
title: NPC travel through load doors
description: How OpenSky picks the "in cell" point, routes a loaded actor to a load door, and moves it
  through.
tags: [engine, ai, packages, navigation, doors]
---

# NPC travel through load doors

The game's rules are on [the Skyrim page](../../skyrim/ai/npc-door-travel.md).

## In OpenSky

- The "in cell" point follows the order above over the cell's persistent references, for a loaded
  actor and for one outside the loaded area.
- The land height of an exterior point comes from the cell's `LAND` record, so the cell does not
  have to be loaded. A city worldspace that takes its land from its parent reads the parent's
  `LAND`. The answer is kept per cell, because reading it walks the plugin's cell groups.
- A loaded actor whose goal is in another interior cell or worldspace asks for a route to that
  place, into a house and out of it alike. The route search runs over the navmesh-info graph, with
  the door costs above, and the path ends in straight lines past the last loaded navmesh. The door
  point is the arrival marker in front of the door, the one the far door's `XTEL` names, because the
  door reference often stands in a wall; the far-side point is the door's own `XTEL` marker. This is
  OpenSky's choice.
- At a load door the actor's walk jumps to the far side, and the door's open sound plays at the
  door. When the far cell is not loaded, the actor is put on the arrival marker, with its heading
  and pitch 0, in the far cell, and it leaves the loaded world. The off-screen schedule then runs
  its package there.
