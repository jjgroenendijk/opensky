---
type: Subsystem
title: Actor behaviour graphs
description: "How OpenSky runs the behaviour graph of each NPC and creature: finding the graph, sharing decoded data, the update distances, and the variables each step sets."
tags: [engine, animation, behavior, ai, app-ui]
---

# Actor behaviour graphs

The game's rules are on [the Skyrim page](../../skyrim/animation/actor-graphs.md).

## Finding the graph

OpenSky resolves the actor's race through its template chain ([actor
records](../actors/actor-resolution.md)). An actor's graph plays only the clips its character file
lists. An object's graph also plays the other clips of its folder.

All actors of one race share one decoded project, one rig, and one clip cache. Only the graph
state is per actor. Decoding and clip loading run off the main actor; the frame drains them.

Until the graph gives a first pose, the actor keeps its own idle or walk clip. The graph gives none
before its base set, its weapon set, and the clips of its start states are loaded
([loading](behavior-clips.md#loading)), so an actor never shows its rest pose at the start.

## Stepping

The graph steps in the world update, right after the idles, so an idle event raised this frame
reaches the graph in the same frame.

| Distance from the camera | Update |
| --- | --- |
| Up to half the full-rate distance (default 1,024 units) | Every frame |
| Up to the full-rate distance (default 2,048 units) | 30 times a second |
| Up to the graph distance (default 6,144 units) | 15 times a second |
| Further, in the air | 4 times a second, because the graph moves the flyer |
| Further, on the ground | Not at all; the actor keeps its last pose |

Both distances are settings, so a crowded scene can trade distance for frame time. The values are
OpenSky's, but for the rate of a [far flyer](../../skyrim/world/dragon-flight.md#far-away).
Movement, perception, and particles use the same distances ([update
bands](../core/update-bands.md)).

Each step sets the locomotion variables from the actor's movement: `Speed`, `Direction`,
`TurnDelta`, `IsSprinting`, `IsSneaking`, `IsNPC`, and the player flags set to false. It sets the
three perspective flags to third person ([first person](../camera/first-person.md)); unset, a
drawn weapon takes the first-person states. It also sets
[`weapAdj`](../../skyrim/animation/weapon-adjust.md) from the NPC's weight and worn armour. A change
of movement raises `moveStart`, `moveStop`, `SprintStart`, `SprintStop`, `SneakStart`, or
`SneakStop`.

The [speed data](speed-data.md) of the actor's project turns `Speed` into the blend
speed the graph plays, and `TurnDelta` is in degrees per second
([locomotion graph](locomotion-graph.md#names)).

`Speed` is the actor's measured travel, divided by its scale and smoothed over 0.2 s, so one
frame without a move does not drop it to zero. The parametric locomotion blender reads it to pick
walk or run. A mover that asks to walk but stays under 10 units per second for 0.5 s is shown to
its graph as stopped: it gets `moveStop`, and `moveStart` again once it moves. Example: an NPC
blocked by another in a doorway stands instead of walking on the spot. The thresholds are
OpenSky's.

## Pose

While a graph runs, it poses the actor. A combat or idle clip that overrides the pose still wins
while it plays.

## Events and variables

A step farther from the listener than its sound's output model reaches is skipped before a voice
starts. Vanilla NPC steps use `SOMMono01800`, whose attenuation ends at 1,800 units, so the game
plays them silent there too. Starting a voice for every step in a full market halved the frame
rate in a Release benchmark.
