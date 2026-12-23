---
type: Engine
title: plugins.txt load order in OpenSky
description: Where OpenSky looks for plugins.txt on macOS, the plugin order it builds, and its
  settings.
tags: [format, plugin, load-order, esm]
---

# plugins.txt load order

The file format and the game's rules are on [the Skyrim page](../../skyrim/formats/plugins-txt.md).

OpenSky has not seen a `plugins.txt` that the game itself wrote on this machine. See
[environment](../tools/environment.md).

## Format

OpenSky keeps the spelling on disk. If the file is not valid UTF-8, OpenSky reads it as
windows-1252. One accented mod name then does not lose the whole order.

## Where OpenSky looks

In this order. The first file found wins.

1. The `OPENSKY_PLUGINS_TXT` environment variable. Used by tests and CLI runs.
2. `OpenSkyPluginsText` in the defaults domain `nl.jjgroenendijk.opensky`, written by
   Settings. The app and `openskycli` share this domain.
3. `<install>/plugins.txt`, next to the game.
4. `~/Library/Application Support/Skyrim Special Edition/plugins.txt`.
5. `drive_c/users/<name>/AppData/Local/Skyrim Special Edition/plugins.txt` inside each
   Windows prefix that exists: the Steam Proton prefix next to the install
   (`<library>/steamapps/compatdata/489830/pfx`), `~/.wine`, and every bottle under
   `~/Library/Application Support/CrossOver/Bottles` or
   `~/Library/Containers/com.isaacmarovitz.Whisky/Bottles`. The shared `Public` user is
   skipped.

If source 1 or 2 names a file that cannot be read, OpenSky reports it. A wrong configured
path is a mistake to show, not a reason to load a different order. Finding no file is not
an error. OpenSky then loads the vanilla masters, as a stock install does.

## The order OpenSky builds

Lowest priority first:

1. The official masters, in this order: `Skyrim.esm`, `Update.esm`, `Dawnguard.esm`,
   `HearthFires.esm`, `Dragonborn.esm`. Only those in `Data/`. A missing DLC is normal.
2. `Skyrim.ccc` entries, in file order.
3. Active (`*`) `plugins.txt` entries, in file order.

A name listed twice keeps its first position. So a master that is also starred in
`plugins.txt` does not move behind the mods.

This usually means a mod was removed without updating the list. Missing entries from the other two
sources are not shown. A missing master means the DLC is not owned.

## Archives without a plugins.txt

The archives open [in the game's order](vfs.md#archive-open-order). Without a `plugins.txt`,
OpenSky makes one choice of its own: it opens the archives of every mod in `Data`, in alphabetical
order, after all the others. The game opens none of them.

This is a deliberate choice of the owner. On a Mac there is often no `plugins.txt`, and the mods
would then lose their archives. The official files are not mods: a `Dawnguard.bsa` stays closed. The
plugins of these mods do not load.

## Plugin masters

OpenSky stops with an error that names the plugin and the master, when a master is missing from
`Data` or its `HEDR` version is above 1.71.

OpenSky adds a newly active master right after the plugin that first names it. A master file then
moves up with the other master files. A master that is not a master file keeps its place among the
rest. Where the game puts it is not known.

## Settings

- Settings (Cmd+,) has a "Plugin Load Order (plugins.txt)" group: the path in use, where it
  came from, "Choose...", and "Search Automatically".
- It has the same buttons and "Reload".

## Not supported

- `loadorder.txt`, which some mod managers write to also order inactive plugins. OpenSky
  does not need it.
- A `plugins.txt` that changes while the app runs. OpenSky reads the order when asked and
  does not watch the file.
