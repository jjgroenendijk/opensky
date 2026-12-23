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
- `NPCDoorTrips` steps each actor through [the steps at the
  door](../../skyrim/ai/npc-door-travel.md#at-the-door): the activate action, the use, the fade, and
  the move. The walker stands at the door meanwhile, and at an automatic door it walks on while it
  fades. An actor that gets another path or stops before its body is gone fades in again and stays.
- `ActionActivate` plays through the idle runtime. An actor without an idle for it, such as a wolf,
  uses the door at once. The door is used on the `ActivationDone` event, or in the update after the
  clip has ended.
- `BodyFades` draws the fade, the same one a script's `Reset` uses. The actor moves in the update
  after the one that hid it, and fades in when its new cell is loaded.
- A leader lands ahead by the room of its followers: the actors whose follow procedure has it as the
  target, and those it commands. They count in the order of their keys, which is OpenSky's choice. A
  follower that is not loaded counts with the player's radius.
- When the far cell is not loaded, the actor is put on the arrival marker, with its heading
  and pitch 0, in the far cell, and it leaves the loaded world. The off-screen schedule then runs
  its package there.
