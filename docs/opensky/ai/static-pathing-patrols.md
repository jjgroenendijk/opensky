---
type: Subsystem
title: Static-pathing patrols
description: How OpenSky walks a Patrol package with "Static Pathing?" set - the curve, the walk, and the choices OpenSky made.
tags: [engine, ai, packages, navigation]
---

# Static-pathing patrols

The game's rules are on [the Skyrim page](../../skyrim/ai/static-pathing-patrols.md).

OpenSky builds the same curve, from the walker's feet through every marker, and sends it as one
walk. It places points along the curve every 128 units, and the last point is the last marker
itself. The walker steers by the game's rule on that row of points: the closest point searched
forward only, the target ahead by its distance from the curve, and the blend of the two. It turns in
place at the start, and moves only along its facing. Its radius in the blend is its capsule radius,
or the end sphere radius for a long body. The walk runs with the walker's full collision query and
ground, with no stuck check, no actor avoidance, and no new path. A blocked walker pushes on, and
the patrol is done only when the walker's centre reaches the line through the last marker and the
walker has slowed down. The deceleration comes from the race's ramp times and the run speed. A
walker whose race has no ramp times stops at the line at once. A walk that fails, for example
because every mover slot is taken, leaves the patrol idle until the package starts again. Every new
walk, navmesh walks included, starts with the turn in place. The player, when a scene package drives
it, walks the same curve with its own capsule.

- [WARNING] The 128-unit spacing of the points along the curve is OpenSky's choice. The game's
  path follower reads the curve itself.
- [WARNING] The end sphere radius as a long body's radius in the blend is OpenSky's choice.
