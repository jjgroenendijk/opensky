---
type: Subsystem
title: Behavior state machines
description: How the behavior graph runtime enters a state, publishes it, orders its transitions, counts conditions it cannot read, and uses crossfade flags.
tags: [engine, animation, havok, hkx, behavior]
---

# Behavior state machines

The game's rules for state machines are on [the Skyrim page](../../skyrim/animation/behavior-state-machines.md).
The rest of the runtime is on the [behavior graph runtime](behavior-runtime.md) page.

## States

Only a machine with no enabled state is counted.

A state whose generator is another `hkbStateMachine` runs it the same way. The runtime publishes
every machine the last update reached, in walk order with the outermost first: the machine name,
the state name, and the crossfade weight.

## Transitions

At equal priority, the state's own
transition beats a wildcard. After that, array order wins. No source consulted documents Havok's
own tie-break, so this order is a choice. A total order keeps two instances stepping the same way.

The root graph searches the global wildcards at the start of its update, before any machine moves.
It finds an active machine by its last update. The events that a referenced graph raised for its
next update are searched too. OpenSky makes one instance of a file for each graph that refers to it,
so a file that two others refer to has two.

The random transition draw is `u / 2^32` from the generator
`u' = u * 1664525 + 1013904223`. Each instance has its own
generator. Its seed, `0x5EED`, is OpenSky's choice. So two
instances stepped the same way pick the same states.

## Transition conditions

Text that does not parse, or names a variable the graph does not declare, is counted
(`transitionConditionUnparsed`, `transitionConditionUnresolved`). The count stays on the one vanilla
condition that fails, because it also catches text the game accepts and this grammar does not.

## Crossfades

Of the effect's `FlagBits`, two bits are used: bit 0 draws only the incoming generator, so the
blend shows no outgoing pose, and the sync bit aligns the clip times
([clip synchronization](behavior-clips.md)).
