---
type: Subsystem
title: Quest alias search
description: How OpenSky searches for a Find Matching Reference alias - where each step reads its references, what answers for a reference outside the loaded area, and the limits of the search.
tags: [engine, quests, aliases, conditions]
---

# Quest alias search

The game's search is on [the Skyrim page](../../skyrim/quests/alias-search.md).

[Quest state](state.md) says when the aliases fill.

## The three steps

| Step | What OpenSky reads |
| --- | --- |
| The loaded area | The references of the loaded cells, with their live state |
| Every cell in memory | Every persistent `REFR` and `ACHR` of the load order, read once at load. The part that lies in searched cells is built once per session |
| The location lists | The unique actors that the lists name and that are not persistent, as stand-in records |

A persistent reference in the loaded area keeps the answer its live state gave in step 1, and is
listed again in step 2 only when it matched.

A reference counts as "in memory" when it is loaded or persistent. The stand-in of a step 3
candidate answers the conditions as the blank actor of the game does.

## Rules that ask the rest of the session

- The dead and disabled answers outside the loaded area come from the saved state.
- "Due to respawn" shares the stored hour and the zone test with the
  [timed respawn](../../skyrim/actors/timed-respawn.md). OpenSky treats each loaded actor as one at
  the High level, so a loaded actor is never due.
- The changes that plugins after the master files make to the ref type lists are read once per
  session. A change counts while its reference is in memory.

## Failing a start

A miss fails a required alias once every step that applies has run. A fill type that OpenSky does
not know never fails a start, because that would show a gap in OpenSky as a rule of the game.
