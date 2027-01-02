---
type: Subsystem
title: Locomotion graph
description: What the player's movement writes into the behavior graph each step - the variables and
  events it drives, and how a name the graph does not declare is reported.
tags: [engine, animation, behavior, locomotion, player]
---

# Locomotion graph

The graph names and the game's own driving of the graph are on [the Skyrim
page](../../skyrim/animation/locomotion-graph.md).

The movement bridge is where input, the behavior graph, and the character controller meet. Its rules
for moving the capsule are on the [walk mode](../world/walk-mode.md) page. This page covers what it
does to a graph instance ([behavior graph runtime](behavior-runtime.md)). The same step
also writes what the actor does, such as an attack or a cast
([actor state graph variables](actor-state-graph.md)).

## One step

Once per fixed 1/120 s step, in this order:

1. write the engine's state into graph variables;
2. raise the events for the changes the step crossed;
3. update the graph;
4. read root motion and the fired events back out.

A step of zero length does none of it.

## Names

Every name is checked against the census of the install's own behavior files.

| Variable | Type | Written as |
| --- | --- | --- |
| `Speed` | real | The gait speed divided by the actor's scale, or 0 when standing |
| `Direction` | real | Fraction of a turn clockwise from facing, in [0, 1): 0 ahead, 0.25 right, 0.75 left |
| `TurnDelta` | real | Turn rate in degrees per second, positive left |
| `IsSprinting`, `IsSneaking` | bool | The resolved gait |
| `iIsInSneak` | int32 | The same sneak state, in its int spelling |
| `iSyncIdleLocomotion` | int32 | 1 from the start of movement to its stop |
| `iSyncSprintState` | int32 | 1 while the actor sprints |
| `VelocityZ` | real | The vertical speed at a landing. Written just before `ActionLand` and nowhere else |
| `SpeedWalk`, `SpeedRun` | real | The configured gait speeds |

The bridge never writes `SpeedSampled` or `bInJumpState`; the graph sets the second one itself.

## Events

The bridge performs an action, such as `ActionMoveStart` or `ActionJump`, and the idle records
attached to that action choose the graph event. So a mod that changes an idle record changes the
movement too, and a graph with other event names needs no code. Without idle records, as in a test,
a built-in event stands in for each action.

`MovementHeading` keeps the turn, the front or back half, and the side last entered, and gives the
turn and direction actions when one changes. The sync variable of an action, such as
`iSyncTurnState`, is written when the action is tried, whether the graph accepts it or not.
`MovementBlendHold` compares the present, wished, and new velocity of a step and gives
`CyclicFreeze` or `CyclicCrossBlend`. Only a graph that declares these two events gets them. The
player and the NPCs use the same two types.

An action is performed only when the state changes, in a fixed order. So a step that changes several
things raises the same sequence on every run. An action that no idle accepts sends nothing.

Ground events start only once the capsule is standing. A door is a reset, and a fresh controller
spends one step finding the ground. Without this rule, every door would report a fall and a landing
the player never made.

## Reporting a name the graph does not declare

Writing a variable and raising an event both answer whether the graph declares the name. The bridge
records both answers instead of dropping the write. A graph that spells a name differently, such as
a mod or a non-player graph, is recorded as a named miss, not as movement that does
nothing. The vanilla `0_master.hkx` has no misses.

A bridge with no graph is a supported setup. Movement still works, and the writes are dropped.

`IsFirstPerson` is the one variable written per instance. It is false on the third-person graph and
true on the first-person one ([first person](../camera/first-person.md)).

## Commands

- `openskycli hkx --blenders` lists the blenders of a graph.
