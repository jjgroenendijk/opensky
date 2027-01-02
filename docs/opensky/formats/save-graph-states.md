---
type: Save Format
title: OpenSky save chunks — graph states
description: Payload layout of the AGRF chunk, the behaviour graph state of each loaded actor in
  an .osav save.
tags: [format, save, animation, behavior]
---

# OpenSky save chunks: graph states

`AGRF` holds the behaviour graphs of each loaded actor, so a load goes on in the middle of a clip.
The rules are on [idle runtime](../../skyrim/animation/idle-runtime.md#what-a-save-keeps). The
container, the key and cell encodings, and the string encoding are on [OpenSky save](save.md).

In this chunk, a list is a uint16 count and then its values. An int is an int32. A node is the name
of a graph node as a string, lowercased, and a uint16 place among the nodes of the file that share
that name, in file order.

The chunk is a uint32 entry count, then per actor:

| Field | Type |
| --- | --- |
| Actor, cell | key, cell |
| Behaviour project, an archive path in lowercase | string |
| The motion the graph last heard about | uint8 flags |
| Graphs: one, or the third-person and first-person graph of the player | list of graphs |

The flag bits are 0 moving, 1 sprinting, 2 sneaking, 3 combat stance, 4 swimming, and 5 in the air.
The first step after a load compares the actor with them. So an actor that was saved in a run and
stands after the load sends `moveStop`. Minimum size: 13 bytes per entry.

## A graph

| Field | Type |
| --- | --- |
| Behaviour file name, empty for the root graph | string |
| State machines that run | list |
| Clips that play: node, time in seconds, time as a part of the clip, plays backwards, loops | list of node, float32, float32, bool, int |
| Event-driven, limb IK, and look-at modifiers: node, flag, values | list of node, bool, list of float32 |
| References to other behaviour files that run | list of nodes |
| Variables: name, type, value | list |
| NIF sequences: name and seconds | list of string, float32 |
| Graphs of the referenced files | list of graphs, at most 32 deep |

A state machine is its node, the int ids of the current and previous state, a bool that is 1 when
its exit events went out, and a list of blends. The first blend is the transition under way, and
each next one is the transition that the one before it interrupted. A blend is the int id of the
state it leaves, the float32 elapsed and whole duration, four ints (blend curve, effect flags,
transition flags, priority), a uint8 silent side (0 none, 1 the old state, 2 the new one), and a
bool that is 1 when the int id of a delayed state follows.

A variable's type is a uint8: 0 a bool, 1 an int, 2 a float32, 3 four float32 values. A referenced
graph leaves out the variables that a graph above it has, because it takes their values from there.

An unknown type, an unknown silent side, and a bool that is not 0 or 1 are rejected.
