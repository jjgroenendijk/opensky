---
type: File Format
title: UI translation strings
description: UTF-16 Interface/Translations/*.txt files and how the game resolves $KEY tokens in the
  UI.
tags: [format, strings, localization, ui, scaleform]
---

# UI translation strings

Scaleform menus and the HUD use `$KEY` tokens instead of literal text, for example
`$Inventory`. A token is looked up in text files at
`Interface/Translations/<name>_<language>.txt`, for example `skyui_se_english.txt`. The file
can be loose or inside a BSA.

This is not the same as the plugin [string tables](strings.md). A string table
holds record text and is keyed by a number. A translation file holds menu text and is keyed
by a name that starts with `$`.

References. The Creation Kit wiki page "Translation files" was offline, so these community
sources were used:

- SkyUI `skyui-lib` wiki [How to](https://github.com/schlangster/skyui-lib/wiki/How-to):
  "The text files have to use the UTF16 Little Endian (aka UCS-2 Little Endian) with BOM
  encoding", "tab-separated string values", and keys start with `$`.
- [ScaleformTranslationPP](https://github.com/VersuchDrei/ScaleformTranslationPP):
  "Scaleform parses keys case-sensitively".

## File layout

- UTF-16 little-endian, starting with the byte-order mark `FF FE`.
- One `$key<TAB>value` pair per line. The key ends at the first tab. The value is the rest
  of the line and may contain more tabs.
- Vanilla-style files end lines with CRLF.
- A key keeps its `$` and its exact case. `$Key` and `$key` are different keys.
- A value may hold `{}` slots.

## Lookup

A token can carry arguments in braces. SkyUI's `skyui-lib` wiki gives this example: the menu
script builds `"$Enemy hits you for {" + myDamage + "} damage."`, and the file holds
`$Enemy hits you for {} damage.<TAB>Enemy hits you for {} damage.` When `myDamage` is 10,
the game shows "Enemy hits you for 10 damage."

The vanilla `translate_english.txt` has no braces at all (checked on the install), so only
mod files use arguments.

The game leaves an unknown `$KEY` visible on screen.

## The vanilla file

Vanilla Skyrim SE ships one file per language at the archive root of the interface folder,
for example `interface\translate_english.txt` in `Skyrim - Interface.bsa` (seen on the
install). The vanilla archives hold no files under `Interface/Translations/`; those come
from SkyUI, other mods, and Creation Club content.

The running game passes every `$KEY` text in a menu movie through the translation files, so a
menu shows real words such as "Settings" in place of `$SETTINGS`.
