---
type: Subsystem
title: Music records (MUSC, MUST)
description: How OpenSky reads MUSC and MUST fields, world links, and music file paths.
tags: [format, plugin, audio, music]
---

# Music records (MUSC, MUST)

The fields and the world links are on [the Skyrim page](../../skyrim/formats/music.md). See
[music runtime](music.md) for how OpenSky plays them.

## MUSC and MUST

The game's music list is described under
[the game's music list](../../skyrim/audio/music.md#the-games-music-list).

OpenSky does not enforce that silent and palette tracks have `FLTV`, and palette tracks have
`DNAM`.

OpenSky keeps null entries in `SNAM` and `TNAM` when it reads them, and drops them only when it
builds the playlist ([palettes](../../skyrim/audio/music.md#palettes)).

## World links

OpenSky reads `RDMO` in any region area.

## Field sizes

- Fixed-size fields are read only at their documented size. A field of another size is
  ignored, because a short read would move every later field.
- List fields (`TNAM`, `SNAM`, `FNAM`) must be a multiple of the element size and not
  empty. Otherwise they give an empty list.

## Path resolution

Music paths have their own rules. In order:

1. Remove a leading `/` or `\`.
2. Drop a path that still has a `:`, because it names a drive.
3. Remove a leading `data\` when the rest starts with `music\`.
4. Otherwise add `music\` in front if it is missing.

A dropped path does not change the order of the others.

The leading separator must be removed, not rejected, because most vanilla tracks start with
`\Data\Music\...`. The VFS already rejects `.` and `..`, so the path cannot leave the data root.

For the file that ships, see [shipped-file resolution](music.md#finding-the-shipped-file).
