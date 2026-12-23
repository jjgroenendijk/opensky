---
type: Game Behaviour
title: Text entry
description: The unused one-line field of `Interface\textentry.swf` and how its result comes back.
tags: [engine, menu, input]
---

# Text entry

The install has a movie with a one-line field and Accept and Cancel buttons. Nothing in the game
opens it, and no other movie refers to it. The race menu has its own name field inside its own
movie, which opens after "Finish and name your character?" ([Done](race-menu-done.md)).

## The movie

`Interface\textentry.swf` places nothing on its stage. It exports one symbol,
`TextEntryClip`, with the class `TextEntryField`. The movie is made to be used with these calls:

1. `_root.attachMovie("TextEntryClip", "TextEntry_mc", 1)` places the field.
2. `SetupButtons()` makes a click on each button call `onAccept` or `onCancel`.
3. `SetPlatform(platform, swapPS3)` picks the button art.
4. `addEventListener("nameChange", scope, callBack)` listens for the result.

`TextField_txt` names the child `TextInputInstance`, a CLIK `TextInput`. Its `text` property holds
the typed text.

The movie sends one event:

| Button | Event |
| --- | --- |
| Accept | `{type: "nameChange", nameChanged: true}`, only when the text is not empty (`GetValidName`) |
| Cancel | `{type: "nameChange", nameChanged: false}` |
