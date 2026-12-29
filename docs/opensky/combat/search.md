---
type: Subsystem
title: Combat search
description: How OpenSky runs the search of a combat group - the state of the group, the steps of each member, and what the world answers.
tags: [engine, combat, combat-ai, npc, detection]
---

# Combat search

The game's rules are on [the Skyrim page](../../skyrim/combat/search.md).

## Who holds what

| Part | Holds |
| --- | --- |
| `CombatGroup` | The search points, and the last blow of each target. A witness can add a point before the search starts |
| `CombatGroupSearch` | The area, the map of seen triangles, and the doors. It exists only during a search |
| `CombatSearcher` | What one member does now, such as a walk to a point or a look behind a door |

All three are values. `CombatLoopRuntime.SearchSteps` moves a group's search on once per fixed step.
`CombatLoopRuntime.SearcherSteps` moves one member on. The fight's own behaviour machine only knows
that the actor searches, and gives no movement order in that time.

A member that goes back into its [combat area](../../skyrim/combat/combat-area.md) stops its search
step and chooses again when it is back.

## What the world answers

The `CombatSearchWorld` port gives the navmesh triangles of the area, those that a member sees, a
straight walk between two places, the load doors, and the fade. The spot search takes an estimate, so
"the shortest way plus the distance to a point" is one search over the navmesh and not one path for
each triangle.

One member looks for an unseen part in a fixed step. The game searches a path over several frames and
closes this step for the others in that time. OpenSky finds the path at once, so the step is closed
only until the next one.

The look behind a door uses the fade that a [reset](../../skyrim/world/cell-reset.md) of a body uses.

A search is not saved.
