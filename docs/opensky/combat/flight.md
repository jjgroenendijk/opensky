---
type: Subsystem
title: Flight in a fight
description: How OpenSky moves a fighter that flees or hides - the escape state, the order in a step, and the way through a load door.
tags: [engine, combat, combat-ai, npc]
---

# Flight in a fight

The game's rules are on [the Skyrim page](../../skyrim/combat/fleeing.md#the-flight-in-a-fight).

`CombatEscape` holds what one fighter does now: it chooses a step, runs to a goal, passes a door, or
hides. It is a value, and it exists only while the fighter flees or hides. The behaviour machine
decides when the fighter flees and gives no movement order in that time.

`CombatLoopRuntime.EscapeSteps` moves the state on once per fixed step. It runs before every other
movement of a fight, so nothing else moves the actor. The first step that works is chosen again only
when a hiding ends.

## What the world answers

The `CombatFlightWorld` port gives the load doors that keep the actor in its encounter zone, the ally
that a path reaches first, the walk through a door, and the flee line. The run to a far place uses
the spot search of the [group search](search.md#what-the-world-answers).

No path of a fight crosses a load door. So the actor first runs to the standing point of the door.
Then a plain walk with a goal behind the door does the rest, and it checks the lock and the key as
every [door trip](../ai/navigation.md) does. An actor whose place is no longer loaded keeps its
combat group, so the group still counts it as fleeing. It leaves the group when the group has no
target.

`openskycli game state social` shows the step of each such fighter as `escapes`.
