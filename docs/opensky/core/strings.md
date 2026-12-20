---
type: Engine
title: Localized string tables in OpenSky
description: How OpenSky decodes string tables, which errors it raises, and how it picks the text
  encoding.
tags: [format, strings, localization, plugin]
---

# Localized string tables

The table layout and the game's rules are on [the Skyrim page](../../skyrim/formats/strings.md).

## Decode rules

- If an ID appears twice in the directory, the first one wins. xEdit does the same.
- A directory offset outside the data block is an error when the file is opened. An entry
  that runs past the end of the block is an error when it is looked up.
- Extra bytes after the data block are allowed. A file shorter than the header says is not.
- A length-prefixed entry without its final null byte is allowed.
- OpenSky uses the [string decoding](../decisions/string-decoding.md) policy: UTF-8
  when the bytes are valid UTF-8, else windows-1252, else ISO 8859-1.

When a table is missing, lookups return nothing and OpenSky logs one error.
