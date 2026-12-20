---
type: Subsystem
title: Relationships (RELA, ASTP) in OpenSky
description: How OpenSky decodes RELA and ASTP, keeps unknown ranks and both secret bits, and
  stores scripted ranks.
tags: [format, plugin, records, relationships, actors, dialogue]
---

# Relationships (RELA, ASTP)

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/relationships.md).

## RELA DATA

A `DATA` shorter than 16 bytes loses its values, but the editor ID still decodes.

## Rank

A value outside 0 to 8 is kept as unknown, with no signed rank. OpenSky does not clamp it,
because a clamp would turn a mod's value into a real rank.

## Two secret flags

OpenSky reads both places. OpenSky keeps both and lets each user of the data choose.

## ASTP titles

When the title for the asked gender is missing, OpenSky uses the other gender's title.

## Scripted ranks

OpenSky stores these changes per actor and saves them in the `RELS` chunk of the
[OpenSky save](../formats/save-actor-chunks.md).

Design choices:

- A scripted rank is stored per placed actor, not per base. The player has no base record
  in OpenSky, and the player is one side of almost every vanilla call. So two placed copies
  of one base do not share a scripted rank. Vanilla scripts name unique actors, so this
  does not show in vanilla.
- A scripted rank is written on both actors, because a relationship is one fact about a
  pair. An actor cannot have a rank with itself.
- A rank outside -4 to 4 is refused, because there is no tenth rank to map it to.
