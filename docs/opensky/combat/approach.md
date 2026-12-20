---
type: Subsystem
title: Combat approach
description: How OpenSky's fighters take their pace from the advance radii and distance bands.
tags: [engine, combat, combat-ai, npc, movement]
---

# Combat approach

The game's rules are on [the Skyrim page](../../skyrim/combat/approach.md).

## In OpenSky

A fighter that approaches its target takes its pace from the bands above:

- Both radii follow steps 1, 2, and 4.
- Beyond the outer radius it runs. In the middle band it moves at 1.33 times its walk speed.
  In the slow band it blends down to its walk speed at the inner radius.
- A new pace reaches a walk that already runs to the same place; the walk does not start over.
- For example, a skeever 300 units from a standing player runs until 128 units plus its
  reach, and then moves at 1.33 times its walk speed.

`openskycli game state packages <ref>` shows the mover's gait under `mover`.
