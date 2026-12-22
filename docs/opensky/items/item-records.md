---
type: Subsystem
title: Item records (MISC, KEYM, SLGM, APPA, BOOK, ALCH, INGR, WEAP, AMMO, CONT, ARMO)
description: How OpenSky decodes carried-item records and uses their book, effect, weapon sound, and container fields.
tags: [format, plugin, records, inventory, items]
---

# Item records

The layouts of these records are on [the Skyrim page](../../skyrim/formats/item-records.md).
This page holds what OpenSky does when it reads them.

## KEYM, SLGM, and APPA

The decoders read every field by name and count the rest (`VMAD`, `MODT`, the `DEST`
destruction fields) in an unread-field tally. A malformed field is counted too, and the rest
of the record still loads. An unknown soul or quality value keeps its number.

`Apparatus.SetQuality` writes the new quality to a component on the player, keyed by the record. So
the save carries it, in the [`APQL` chunk](../formats/save.md).

## BOOK

If a mod sets both the "teaches skill" and the "teaches spell" flags, OpenSky reads a spell.

## Effect lists

An `EFIT` without an `EFID` before it is dropped. An `EFID` without an `EFIT` still counts,
with magnitude 0.

## WEAP

OpenSky starts the `NAM7` loop on each swing event and stops it on the `attackStop` event, so a
chain of swings keeps it playing. The `UNAM` loop plays while the holder is alive, for the
player and for NPCs near the listener.

## CONT contents

OpenSky counts a mesh as animated when it has both an `Open` and a `Close` sequence, the
meshes whose lid it animates.

For a container with the "show owner" flag, the prompt takes the owner from the theft rules
([crime and bounty](../crime/bounty.md)). The player's name is the one from the race menu.
