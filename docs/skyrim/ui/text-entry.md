---
type: Game Behaviour
title: Text entry
description: The one-line name field of `Interface\textentry.swf` and how its result comes back.
tags: [engine, menu, input]
---

# Text entry

The text entry screen is a one-line field with Accept and Cancel buttons. No source names the game
action that opens it.

## The movie

`Interface\textentry.swf` places nothing on its stage. It exports one symbol,
`TextEntryClip`, with the class `TextEntryField`. The game builds the field itself, as
measured on the install:

1. `_root.attachMovie("TextEntryClip", "TextEntry_mc", 1)` places the field.
2. `SetupButtons()` makes a click on each button call `onAccept` or `onCancel`.
3. `SetPlatform(platform, swapPS3)` picks the button art.
4. `addEventListener("nameChange", scope, callBack)` listens for the result.

`TextField_txt` names the child `TextInputInstance`, a CLIK `TextInput`. The game writes
the typed text to its `text` property.

The movie sends one event:

| Button | Event |
| --- | --- |
| Accept | `{type: "nameChange", nameChanged: true}`, only when the text is not empty (`GetValidName`) |
| Cancel | `{type: "nameChange", nameChanged: false}` |
