---
type: Save Format
title: OpenSky save chunks — player and map
description: Payload layouts of the PIDN, PCPX, MRKS, FOGS, PMRK, PEXT, and RIDE chunks in an .osav
  save, the player's identity, face, map state, and rides.
tags: [format, save, world-state, map, race-menu]
---

# OpenSky save chunks: player and map

These chunks hold the player's identity and face, and the map's markers and fog, in an `.osav`
file. The container and the key and cell encodings are on [OpenSky save](save.md). The
rules for every chunk on [save chunks: world and scripts](save-world-chunks.md) apply
here too.

## PIDN: player identity

One entry for the player: the key, the cell, the race as a uint32 FormID, a sex byte (1 is
female), and the name as a string of at most 64 characters. The face follows: a uint32
count and that many float32 `NAM9` sliders, a uint32 count and that many int32 `NAMA`
values, a uint32 count and that many head part FormIDs, the hair color FormID (0 for none),
a uint32 tint count with per tint a uint16 mask index, four color bytes, and a float32
strength, then the float32 weight and height. See [race menu](../ui/race-menu.md).
Minimum size: 12 bytes per entry.

## PCPX: player complexion

One entry for the player: the key and the uint32 FormID of the chosen complexion,
a `TXST` from the race's `FTSM` or `FTSF`. A save without it keeps the race default face
texture. It merges onto the `PIDN` face of the same key. Minimum size: 11 bytes per entry.

## MRKS: map markers

One entry per stored [marker](../ui/world-map.md): the key, the cell, and one flag byte. Bit 0
is visible, bit 1 discovered, bit 2 can travel to; any other bit is rejected. Minimum: 9 bytes.

## FOGS: local map fog

One entry for the player: the key, the cell, then two lists.

1. A uint32 unit count, then per unit the cell, the block's x and y as int8, and four uint64
   mask words. Bit `16 × row + column` is the square at that row and column, counted from the
   unit's south-west corner; word `n` holds bits `64n` to `64n + 63`. The block is 0, 0 for an
   exterior cell and runs from -128 to 127 indoors. Units are in save order: exteriors before
   interiors, then by coordinate or FormID, then by block.
2. A uint32 count of fully seen exterior cells, then each cell's x and y as int32.

Minimum size: 13 bytes per entry, 39 per unit (an interior one), and 8 per fully seen cell. The
layout follows the game's [fog](../../skyrim/ui/local-map.md#fog). An older save holds `FOGM`, an 8
by 8 grid per cell; it is skipped as an unknown chunk, so its fog starts over.

## PMRK and PEXT: custom map marker and last place outside

One entry for the player: the key, the cell, a worldspace editor ID as a string, then x, y, and z
as float32. A value that is not finite is rejected. Minimum size: 21 bytes per entry. `PMRK` holds
the [custom marker](../ui/world-map.md#custom-marker) in the map worldspace. `PEXT` holds the
worldspace and position the player had just before they last moved inside
([the player marker](../../skyrim/ui/world-map.md#the-player-marker)).

`PIDN`, `PCPX`, `MRKS`, `FOGS`, `PMRK`, and `PEXT` merge into the `RDLT` deltas by key.

## RIDE: rides

One entry per actor that rides, and one for a player with a last ridden horse: the rider's key, the
cell, and a flag byte. Then the key of what it rides (bit 0) and the key of the last ridden horse
(bit 2). Bit 1 marks a vehicle that `SetVehicle` gave the actor; without it the rider is in a
saddle. A ridden dragon (bit 3) adds a float32, the seconds left after a cancelled landing, and a
byte for the order that waits: 0 none, 1 land, 2 flight, 3 return to the travel point. Its bit 4
says that it flies and bit 5 that its flight mark is on. Bit 6 adds the three float32 coordinates of
the orbit marker. A landing that already began is stored as a waiting land order, which is carried
out at once after the load. The tether of a cart to its horse is not kept
([riding](../../skyrim/world/riding.md#saving-and-loading)). Minimum size: 9 bytes per entry.
