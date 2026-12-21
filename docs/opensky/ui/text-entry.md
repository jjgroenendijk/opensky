---
type: Subsystem
title: Text entry
description: How typed keys reach the text entry screen and how OpenSky shows the field without the movie.
tags: [engine, menu, input]
---

# Text entry

The movie's contents are on [the Skyrim page](../../skyrim/ui/text-entry.md). The arcane
enchanter opens it to name an item ([crafting menu](crafting-menu.md)).

## Input

The movie's own `TextInput` does not take keys in OpenSky. The game view sends typed
characters to the screen instead, the same way the race menu takes a name:

- A character key adds its character, up to 64, or up to the limit the caller sets. An
  enchanted item's name takes 32 characters, the PC limit on
  [UESP](https://en.uesp.net/wiki/Skyrim:Enchanting).
- Delete and Backspace remove the last character.
- Enter calls the movie's `onAccept`, and Escape calls `onCancel`, so the movie's own rule
  for an empty name holds.

Without the movie, a text panel shows the field. Enter accepts a text that is not empty.
