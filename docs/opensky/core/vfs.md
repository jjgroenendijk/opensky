---
type: Engine
title: Virtual file system (resource lookup)
description: How OpenSky finds a game resource path in loose files and BSA archives.
tags: [engine, vfs, archive, io]
---

# Virtual file system

The virtual file system (VFS) turns a game resource path, for example
`meshes\clutter\cup.nif`, into bytes. The bytes come from a loose file under `Data/` or from
a BSA archive. The code is in `src/Sources/OpenSkyGameData/`.

These rules are OpenSky's own. They match what the game and mod tools do.
The game's archive order is on [the Skyrim page](../../skyrim/formats/vfs.md).

## Path keys

- Paths ignore case, and `/` is the same as `\`. The key is lowercase with backslashes and
  no double separators.
- An empty path, or a path with a `.` or `..` part, is rejected. Game data never uses them,
  and they could leave the data root.

## Lookup order

1. A loose file under `Data/`. Mods expect loose files to win over archives.
2. The archives. The archive opened last wins, so plugin archives win over base archives.
3. Nothing found: the lookup fails.

Loose lookup matches each path part without case. This works on case-sensitive disks too.
The directory listings are cached and never refreshed. A file added to `Data/` while
OpenSky runs is not seen.

## Archive open order

The first archive opened has the lowest priority.

1. The INI lists `sResourceArchiveList`, then `sResourceArchiveList2`, from the `[Archive]`
   section. Both `Skyrim_Default.ini` and `Skyrim.ini` in the install root are read, and
   `Skyrim.ini` wins per key. When neither file has either key, OpenSky uses a built-in copy
   of the vanilla Skyrim SE 1.6 lists.
2. `Update.bsa`.
3. The archives of the plugins that `Skyrim.ccc` lists and that are in `Data/`:
   `<plugin>.bsa`, then `<plugin> - Textures.bsa`.
4. The same two names for each starred line of `plugins.txt`, in file order. The plugin itself does
   not have to exist. When there is no `plugins.txt`, see [archives without a
   plugins.txt](plugins-txt.md#archives-without-a-pluginstxt).

Archive names match the files in `Data/` without case. A name listed twice counts once. A
listed archive that does not exist is logged and skipped. For example, `Skyrim - Patch.bsa` in the
vanilla INI is logged and skipped. `MarketplaceTextures.bsa` is never opened.

## Opening and errors

- An archive reads its tables on the first lookup, not when the VFS is built. File data is
  read only when asked for (see [BSA](bsa.md)).
- A broken archive is logged once and skipped from then on. Lookups fall through to the
  archives below it. This is never fatal, because mods sometimes ship broken files.
- A broken file inside a good archive gives an error to the caller. The lookup does not
  fall through to a lower copy. The game behaves the same way.
