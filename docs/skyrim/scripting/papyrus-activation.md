---
type: Game Behaviour
title: Papyrus activation and world natives
description: What activation does to the activate children of a reference, how often OnTrigger repeats,
  and how a script's Activate treats the player's control lock.
tags: [engine, papyrus, interaction, runtime-state]
---

# Papyrus activation and world natives

## OnActivate

Every activation, from the use key, a script, or an NPC's package, then activates the target's
resident `XAPR` activate children. The one exception is the player activating furniture: that
activation skips the children. For each child, the delay its `XAPR` entry stores for this parent
decides when:

- a delay of 0 or less activates the child at once, with the parent as the activator;
- a delay above 0 queues the parent. Each later update adds the frame time and activates every
  child whose delay has passed, again with the parent as the activator. The parent leaves the
  queue when all its children are done.

A flag on the parent passes the original activator to the children instead of the parent; which
flag is not known. A child with "parent activate only" refuses any activator that is not one of its
parents, player or NPC. [Traps](../physics/traps.md) has the details.

## OnTrigger

While an actor stays inside a trigger volume, `OnTrigger(akActionRef)` repeats "approximately two
times a second" ([OnTrigger](https://ck.uesp.net/wiki/OnTrigger_-_ObjectReference)).

## World natives

A script's `Activate` does not read the player's Activate control lock: a script can activate a door
for the player while the controls are locked. Whether a load door then also moves the player is not
known.

`SetOpen` and `GetOpenState` read the open state as 1 (open), 2 (opening), 3 (closed), or 4
(closing).
