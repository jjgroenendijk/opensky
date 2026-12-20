---
type: Subsystem
title: Actor tilt and angles
description: "How OpenSky stores and draws an actor tilt."
tags: [engine, actors, movement, collision, game-behaviour]
---

# Actor tilt and angles

The game's rules are on [the Skyrim page](../../skyrim/actors/actor-tilt.md).

OpenSky stores an actor's tilt pitch and roll in its X and Y angles and draws them in the game's
order: heading first, then pitch about the actor's own right axis, then roll. The placed X and
Y of an `ACHR` are not drawn. The blend, the 5-second hold, the long-body probe rays, the resets
on `SetAngle`, `SetPosition`, `MoveTo`, and resurrect, and the riders and passengers follow the
rules on the Skyrim page. `openskycli game state packages <ref>` shows the `angles`, and
`openskycli game debug angle` turns a reference as `SetAngle` does.
