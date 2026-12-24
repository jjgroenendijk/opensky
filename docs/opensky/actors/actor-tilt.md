---
type: Subsystem
title: Actor tilt and angles
description: "How OpenSky stores and draws an actor tilt."
tags: [engine, actors, movement, collision, game-behaviour]
---

# Actor tilt and angles

The game's rules are on [the Skyrim page](../../skyrim/actors/actor-tilt.md).

OpenSky keeps an actor's ground tilt apart from its stored angles: X is the look pitch, Y is
kept, and Z is the heading. The tilt pitch and roll are drawn in the game's order: heading
first, then pitch about the actor's own right axis, then roll. The save keeps the tilt with the
actor's movement data. The placed X and Y of an `ACHR` are not drawn.

Each part follows the rules on the Skyrim page:

- the blend, the 5-second hold, and the long-body probe rays;
- the navmesh target after `SetAngle`, `SetPosition`, and `MoveTo`, and for a far walker;
- the resets on a get-up, a resurrect, and the end of a pair;
- the root turns a paired clip adds;
- the `EnableCharacterPitch` and `DisableCharacterPitch` graph events, which switch an actor's
  front/back tilt over its race flag;
- the riders and passengers;
- a horse the player rides, which leans as it does without a rider.

`openskycli game state packages <ref>` shows the `angles`: `lookPitch`, `angleY`, `heading`,
`tiltPitch`, and `tiltRoll`. `openskycli game debug angle` turns a reference as `SetAngle` does.

The far walker's view test uses a cone of 55 degrees either side of the camera's forward axis.
