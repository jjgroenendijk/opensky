---
type: Subsystem
title: Velocity obstacles
description: How OpenSky's velocity-obstacle steering is built and driven from the command line.
tags: [engine, navigation, pathfinding, actors, ai, avoidance]
---

# Velocity obstacles

The game's rules are on [the Skyrim page](../../skyrim/ai/velocity-obstacles.md). OpenSky builds
the steering, the ranks, and the 1 s blocked limit.

`openskycli game debug avoidance on|off` sets the switch, and `state packages <ref>` shows
`moverSteering`: `zones`, or `velocityObstacles` with the heading taken and the blocked time.
