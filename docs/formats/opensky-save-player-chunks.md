---
type: File Format
title: OpenSky save chunks — player and map
description: Payload layouts of the PIDN, PCPX, MRKS, FOGM, PMRK, and PEXT chunks in an .osav
  save, the player's identity, face, and map state.
tags: [format, save, world-state, map, race-menu]
---

# OpenSky save chunks: player and map

These chunks hold the player's identity and face, and the map's markers and fog, in an `.osav`
file. The container and the key and cell encodings are on [OpenSky save](opensky-save.md). The
rules for every chunk on [save chunks: world and scripts](opensky-save-world-chunks.md) apply
here too.

## PIDN: player identity

One entry for the player: the key, the cell, the race as a uint32 FormID, a sex byte (1 is
female), and the name as a string of at most 64 characters. The face follows: a uint32
count and that many float32 `NAM9` sliders, a uint32 count and that many int32 `NAMA`
values, a uint32 count and that many head part FormIDs, the hair color FormID (0 for none),
a uint32 tint count with per tint a uint16 mask index, four color bytes, and a float32
strength, then the float32 weight and height. See [race menu](../engine/race-menu.md).
Minimum size: 12 bytes per entry.

## PCPX: player complexion

One entry for the player: the key, the cell, and the uint32 FormID of the chosen complexion,
a `TXST` from the race's `FTSM` or `FTSF`. A save without it keeps the race default face
texture. It merges onto the `PIDN` face of the same key. Minimum size: 11 bytes per entry.

## MRKS: map markers

One entry per stored [marker](../engine/world-map.md): the key, the cell, and one flag byte. Bit 0
is visible, bit 1 discovered, bit 2 can travel to; any other bit is rejected. Minimum: 9 bytes.

## FOGM: local map fog

One entry for the player: the key, the cell, a uint32 row count, then per explored cell the cell
and a uint64 mask, one bit per square of an 8 by 8 grid. Rows are in save order: exteriors before
interiors, then by coordinate or FormID. Minimum size: 9 bytes per entry and per row. The game's
[fog](../engine/local-map.md#fog) has 16 by 16 squares per cell and keys interiors by block.

## PMRK and PEXT: custom map marker and last place outside

One entry for the player: the key, the cell, a worldspace editor ID as a string, then x, y, and z
as float32. A value that is not finite is rejected. Minimum size: 21 bytes per entry. `PMRK` holds
the [custom marker](../engine/world-map.md#custom-marker) in the map worldspace. `PEXT` holds the
worldspace and position the player had just before they last moved inside
([the player marker](../engine/world-map.md#the-player-marker)).

`PIDN`, `PCPX`, `MRKS`, `FOGM`, `PMRK`, and `PEXT` merge into the `RDLT` deltas by key.
