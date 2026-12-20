---
type: Subsystem
title: UI translation strings in OpenSky
description: How OpenSky parses translation files, merges them, and resolves $KEY tokens and
  arguments.
tags: [format, strings, localization, ui, scaleform]
---

# UI translation strings

The file layout and the game's use of it are on [the Skyrim page](../../skyrim/formats/translation-strings.md).

## Parse rules

- The byte-order mark sets the byte order: `FF FE` little-endian, `FE FF` big-endian. With
  no mark, OpenSky assumes little-endian, as the source says.
- Lines may end with CRLF or LF. In Swift, CRLF is one `Character`, so splitting on `"\n"`
  misses CRLF lines. The parser splits on `Character.isNewline`.
- A line without a tab is skipped. An empty key is skipped. An empty value is kept.
- When a key appears twice in one file, the later line wins.
- Invalid UTF-16, such as a lone surrogate, fails that file only. OpenSky logs it and skips
  the file.

## Lookup

OpenSky merges all files for the chosen language into one map. Files load in sorted path
order, and the last file wins when two share a key.

The parser keeps the raw value of a `{}` slot; the lookup fills the slots.

OpenSky resolves a token with arguments in these steps:

1. A token that is a key as written resolves to its value. No argument is read.
2. Otherwise each `{...}` group is one argument. The key is the token with each group
   emptied to `{}`. For example, `$Pair{a}{b}` looks up `$Pair{}{}`.
3. Each `{}` in the value takes the next argument, in order. A `{}` past the last argument
   stays `{}`.
4. An argument that starts with `$` is resolved first, by the same steps. So `$Pair{$Gold}{3}`
   shows the value of `$Gold`. The wiki calls the feature "nested translations"; that the
   argument itself is looked up is OpenSky's reading of that name, not a tested game fact.
5. Braces that do not pair up, or a key that is not found, leave the whole token as written.

A token that is not found is shown as it is, for example `$Unknown`. A string without `$`
is also shown as it is.

OpenSky loads the vanilla file first, then each `Interface/Translations/` file over it.
