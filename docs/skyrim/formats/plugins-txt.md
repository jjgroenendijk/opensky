---
type: File Format
title: plugins.txt load order
description: The text-file load order Skyrim SE uses, where the game writes it, and the plugin
  order the game builds.
tags: [format, plugin, load-order, esm]
---

# plugins.txt load order

`plugins.txt` is a plain text list. It says which plugins load and in what order. When two
plugins define the same record, the later one wins. So every merge of records across
plugins depends on this file.

Reference: [libloadorder](https://github.com/Ortham/libloadorder), the load order library
that LOOT and several mod managers use. It describes the enable flag and the text-file load
order system.

## Format

One plugin file name per line. The first line loads first, and every later line wins over
it. Skyrim SE uses the "text-file based" system: the same file holds the order and the
on/off state.

| Line | Meaning |
| --- | --- |
| `*Mod.esp` | Active. The `*` is the enable flag |
| `Mod.esp` | Installed but turned off. Not loaded |
| `# text` | Comment |
| empty | Ignored |

Names are file names inside `Data/`, not paths. They match without case, because tools do
not always write the spelling on disk. The file is
normally UTF-8, sometimes with a byte-order mark.

The game removes only the line end. It does not trim spaces, and it does not remove a byte-order
mark, so a mark before the first name most likely spoils that line. It reads at most 511 characters
per line and drops repeated names.

The official masters cannot be turned off and do not need to be listed. The game always
loads `Skyrim.esm` and `Update.esm`, and always keeps the official masters first.

Creation Club content is listed in `Skyrim.ccc` in the install root. It has one name per
line and no enable flag. An entry is active when its file is in `Data/`. `Skyrim.ccc` lists
everything Creation Club sells, not what is installed; on a stock install most of its entries
are absent.

## Where the file lives

The game writes it to `%LOCALAPPDATA%\Skyrim Special Edition\plugins.txt` on Windows. There
is no macOS version of Skyrim SE. So on a Mac this folder exists only inside a Windows
compatibility layer (Proton, Wine, CrossOver, or Whisky). It does not exist at all when the
install was copied from a Windows machine.

### When the file is missing

There is no error, and no plugin counts as starred. The game loads:

- `Skyrim.esm` and `Update.esm`;
- `Dawnguard.esm`, `HearthFires.esm`, and `Dragonborn.esm`, when present;
- every plugin of `Skyrim.ccc` that is in `Data`.

A list of up to 10 test files in the INI can add plugins. The game writes the file again later, from
its menus.

## Plugin masters

Before any record loads, the game checks each active plugin's `MAST` list, and the masters of
those masters in turn:

- A master that is in `Data` but not active becomes active, and its own masters are checked.
- A master missing from `Data`, or one whose `HEDR` version is above 1.71, stops the load
  before any record is read. The game then goes on with no forms and crashes at start.
- An active plugin whose own version is above 1.71 is dropped from the load. That is not
  an error.
- `Update.esm` is always active.
- The `Skyrim.ccc` plugins come after the official files, in the order of that list.

Then the game orders the files: those with the master flag `0x1` first, then the rest, each
group in list order. A master file's own masters move ahead of it. A `.esm` or `.esl` name
counts as `0x1`, whatever the header says ([FormIDs](formid.md#tes4-record)).

Example: `plugins.txt` stars `Mod.esp` and `Flagged.esp`. `Mod.esp` names `Base.esp` as a
master, and `Flagged.esp` has `0x1` set. The order becomes `Skyrim.esm`, `Flagged.esp`,
`Mod.esp`, `Base.esp`. `Base.esp` joins only because `Mod.esp` needs it.

## Archive order

At start-up the game opens archives in this order. A later archive wins over an earlier one
([resource IDs](bsa.md#resource-ids)):

1. the first archive list of the INI;
2. the second archive list of the INI;
3. `Update.bsa`;
4. for each `Skyrim.ccc` line whose plugin is in `Data`: `<plugin>.bsa`, then `<plugin> -
   Textures.bsa`;
5. for each starred line of `plugins.txt`, in file order: the same two names.

- The stock INI's first list is Misc, Shaders, Interface, Animations, Meshes0, Meshes1, and Sounds.
  Its second list is Voices_en0, Textures0 to Textures8, and Patch.
- A name that is already open is not opened again.
- The order follows the lines of `plugins.txt`, not the final plugin order.
- For a starred line the game does not check that the plugin exists. The archive is enough.
- The archive of a plugin that is in `Data` but not active is never opened, unless the plugin is in
  `Skyrim.ccc`.
- A plugin that becomes active only because another plugin needs it as a master does not get its
  archives opened either.
- Without a `plugins.txt`, only steps 1 to 4 run.

See [virtual file system](vfs.md).
