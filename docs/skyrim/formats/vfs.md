---
type: File Format
title: Resource lookup in the game
description: Which archives the game opens for a plugin, and which archives of the vanilla install
  go unused.
tags: [engine, vfs, archive, io]
---

# Resource lookup in the game

Background on archive loading: UESP
[Archive File Format](https://en.uesp.net/wiki/Skyrim_Mod:Archive_File_Format).

## Archive open order

For each `.esm`, `.esp`, or `.esl` in `Data/`, the game opens `<plugin>.bsa`, then
`<plugin> - Textures.bsa`, when they exist. UESP describes this automatic loading.

The vanilla INI lists `Skyrim - Patch.bsa`, which current installs do not ship.
`MarketplaceTextures.bsa` matches no plugin and no INI entry. The game uses it only for
Creation Club menu previews.
