---
type: Subsystem
title: Factions in OpenSky
description: How OpenSky reads FACT records and stores faction membership at runtime.
tags: [format, plugin, records, factions, crime, vendor, actors]
---

# Factions in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/factions.md).

OpenSky reads only the `CRVA` fields the data reaches. A missing field stays missing, not 0, so
each user decides what it means. For a missing steal multiplier, crime uses 1, so a 12-byte
`CRVA` still charges the full item value. A missing `CRVA` is not an error.

A rank title with no open rank group is counted and ignored, never given to the wrong rank.

OpenSky follows xEdit for `VENV` and counts records where the word at offset 6 is not 0. The
count stays so that a plugin that disagrees shows up, instead of giving a radius in the tens of
thousands. OpenSky keeps the `PLVD` middle value raw.

## Runtime membership

OpenSky stores the current memberships per actor and saves them in the `FCTN`
chunk of the [OpenSky save](../formats/save-actor-chunks.md).

Design choices:

- An actor's `SNAM` list is copied in the first time something asks about that actor, not
  when the cell loads. A street of people the player never meets then writes nothing. A
  membership that is already stored wins over the copied one, so an earlier promotion is
  not undone.
- Joining a faction that the load order does not have is refused. Its key could never be
  read back.
- A stored membership whose faction disappears (a plugin was removed) is kept but not
  shown. Removing a plugin must not destroy progress.
- All `XNAM` relations of the load order are put into one table keyed by the two factions.
  Hostility asks about every pair of memberships of two actors, several times per frame,
  and some factions have up to 85 relations.
