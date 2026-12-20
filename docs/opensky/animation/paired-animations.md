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

## Whose event is it

OpenSky sends the `PlayAnim01` annotation, like every annotation, to the scripts and effect graphs
that listen on the actor.

## Ending a pair

- OpenSky learns whether a graph handled `PairEnd` after the graph's next update, so it sends
  `PairedStop` one update later than the game. The player's graph always counts as handling it.
- [WARNING] A pair whose synchronized clips never stop ends after
  `PairedAnimationCore.maximumSeconds` (30 s). The game has no time limit.
- OpenSky counts the 3 s mark limit from the start of the pair, because both actors join it in the
  same frame. [WARNING] Whether the game's 3 s clock stops while a menu is open is not known.
  `IsInKillMove` is true when the pair's event starts with `pa_KillMove`. [WARNING] This is
  OpenSky's reading of the event names.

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
