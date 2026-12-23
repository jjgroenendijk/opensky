---
type: Subsystem
title: AI process levels
description: "How OpenSky builds the process level rule and runs the low levels by it."
tags: [engine, ai, performance, actors]
---

# AI process levels

The game's rules are on [the Skyrim page](../../skyrim/ai/ai-process-levels.md). OpenSky builds the
rule and runs the Middle-low and Low levels by it.

## In OpenSky

OpenSky loads and attaches a cell in one step, so a loaded actor is always High, and
Middle-high stays empty. An actor that no loaded cell holds is Low
([unloaded actors](../actors/unloaded-actors.md)), or Middle-low when it stands in the
exterior of the loaded worldspace: the game keeps a worldspace's persistent cell loaded, and
OpenSky gives no such actor a body.

Both levels update by the rule: every 0.15 / `TimeScale` game hours a Middle-low pass starts,
and every 0.30 / `TimeScale` a Low pass. In a pass each actor in turn takes its package and
runs its steps. The time is read after every 10 actors. Over the frame's budget, the pass stops
and goes on in the next frame from the same place.

## The cheap versions

`OffscreenStepper` runs the cheap version of each procedure, with the rules of the game's
[table](../../skyrim/ai/ai-process-levels.md#procedures-by-level). It shares the procedure tree and
the state of each step with the full version, so a change of level goes on at the same step.

## Reading the levels

`openskycli game state assist` shows under `processLevels` the count of actors on each level,
`lowUpdateGameSeconds`, the pass (`lowPassPlace` of `lowPassLength`), `budgetMilliseconds`, and
`overBudgetCount`, the passes that stopped over budget.
