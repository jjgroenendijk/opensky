---
type: File Format
title: Story manager records
description: Skyrim SE SMBN, SMQN and SMEN story-manager nodes.
tags: [format, plugin, quest]
---

# Story manager records

The story manager starts quests when game events happen. Its nodes form a tree: event nodes
(`SMEN`) name an event, branch nodes (`SMBN`) group children, and quest nodes (`SMQN`) list
the quests to start. The runtime is on the [story manager](../quests/story-manager.md) page.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## Fields

All three types share one layout.

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `PNAM` | FormID | Parent node |
| `SNAM` | FormID | Previous sibling, null for the first child |
| `CITC`, `CTDA` | conditions | When the node may run |
| `DNAM` | uint32 | Flags: 0x01 random, 0x02 warn if no child quest started (no reader found; not confirmed); quest nodes add 0x10000, 0x20000, 0x40000 |
| `XNAM` | uint32 | Maximum concurrent quests; 0 is no limit |
| `MNAM` | uint32 | Number of quests to run |
| `QNAM` | uint32 | Declared quest count |
| `NNAM` | FormID | A `QUST`, repeated |
| `FNAM` | uint32 | After an `NNAM`: bit 0x1 gives a reset wait of 24 hours |
| `RNAM` | float | After an `NNAM`: hours until reset, which replaces the 24 hours |
| `ENAM` | 4 chars | Event type of an `SMEN`, such as `KILL` |

Sibling order comes from the `SNAM` chain, not from file order.

## The tree

In the vanilla data every `SMEN` sits under one branch node named `Root`.

On the five masters the 657 nodes form one tree, 6 levels deep. Every parent resolves.
10 child groups have a split sibling chain.
