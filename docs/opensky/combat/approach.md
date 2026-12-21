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

- `CombatAdvanceSettings` works out both radii, with the stagger factor, the group factor, and
  the fall back to `Mid`. The group factor applies only against the player. The group is
  every fighter on the player that saw it in the last 5 s and is within its own reach plus 512
  units of it.
- `CombatApproachRule` picks the pace: a sprint, a run, or a level from half of walk to run. In the
  slow band the mover brakes at `fCombatApproachTargetSlowdownDecelerationMult`.
- The machine works the pace out at each approach command. Between two commands it does so every
  0.25 s, and every 0.05 s in the slow band.
- A new pace reaches a walk that already runs to the same place; the walk does not start over.
- For example, a skeever 1000 units from a standing player sprints until 768 units plus its
  reach. It runs until 128 units plus its reach, and then moves between its walk and its run.

The target's retreat speed is added in units a second, and the sum is then placed on the level
scale. The sum is at most the run speed. The [unverified values](unverified-values.md) list the sprint
speed of a race.

`openskycli game state packages <ref>` shows the mover's gait under `mover`.
