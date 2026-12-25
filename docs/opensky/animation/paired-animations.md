---
type: Subsystem
title: Paired animations
description: How OpenSky starts, moves, filters the events of, and ends a pair, and how to check it
  with the tools.
tags: [engine, animation]
---

# Paired animations

The game's rules are on [the Skyrim page](../../skyrim/animation/paired-animations.md).

The facts there were read from the install with `openskycli hkx` and `openskycli animation` (see
[Checking it](#checking-it)).

## Which event each actor takes

[WARNING] The `pa_` rules are OpenSky's reading of the vanilla names and graphs.

## Starting a pair

`openskycli game debug paired` starts a pair: the first actor leads and the second is the partner.

An NPC's dismount starts its pair by the event alone, with no idle record: the rider leads and the
horse is the partner ([vehicles](../world/vehicles.md#an-npc-gets-off-a-horse)). The pair then places
neither actor.

## Whose event is it

OpenSky sends the `PlayAnim01` annotation, like every annotation, to the scripts and effect graphs
that listen on the actor.

## Ending a pair

When the first synchronized clip stops, each actor gets `PairEnd`. OpenSky asks the graph
whether it would take the event before it is raised, so `PairedStop` goes out in the same
update. A pair has no time limit. The 3 s mark limit counts on the real-time clock from the last
actor to join. `IsInKillMove` is true when the pair's event starts with `pa_Kill`.

## Kill-move deaths

The idle coordinator keeps a hold for each actor of a kill move: the partner, whether a death
was tried, and the 15 s timer. The zero-health check asks the hold first, so a killing blow
during the move only notes the death. `KillActor` and `KillMoveEnd`, from the actor's graph or
its idle clip, end the hold and ask for the death with the killer the game records. The timer
counts on the idle clock and waits while the actor flies.

## Synced movement

The evaluator publishes, beside the pose, where the clip starts the actor and its root track now.
The idle coordinator works out the marks from them once both graphs have loaded their clip, and moves
an actor whose clip has `m_bApplyMotionFromRoot`. Without the flag the pose keeps its root bone, which
every other clip gives back as root motion. The vehicle pass places a rider that gets on or off.

An actor on its way to the mark keeps its own height while it moves, because the ground drops
the vertical part of the synced motion. A dead actor is placed on the mark whole. The root's X
and Y turns of a paired clip add to the actor's tilt, and the end of the pair clears each axis
its race does not tilt ([actor tilt](../actors/actor-tilt.md)). While the graph's `bIsSynced`
is true, an NPC graph refuses the draw and sheathe events, and the player's weapon toggle waits.

## Clips that store a NaN

OpenSky reads that part as its identity, so the clips play
([animation](../../skyrim/formats/hka-animation.md#vector-track)).

## Checking it

- `openskycli hkx <graph> --transitions <text>` lists each transition event with that text
  and the states it enters.
- `openskycli hkx <graph> --raise <event>` prints `paired clip <prefix>|<clip>` for each
  paired clip the event reaches.
- `openskycli animation <clip> --annotations` prints the track groups and each annotation
  with its track.
- `openskycli game debug paired <ref> <target> <idle>` plays a paired idle in the running
  game, and `state paired` shows each pair: its idle and event, and each actor's paired
  clips.

## Kill moves on the player

An NPC's killing swing on the player may play a kill move, as in the game. The camera leaves first
person for third person.
