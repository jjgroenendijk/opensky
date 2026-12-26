---
type: Game Behaviour
title: Race menu Done
description: What the race menu's Done button asks, and how the name field ends the menu.
tags: [engine, ui, menu]
---

# Race menu Done

Done ends the [race menu](race-menu.md). It asks a question first, and the full menu then asks
for the player's name.

```mermaid
stateDiagram-v2
    [*] --> Open
    Open --> Question: Done key or button
    Question --> Open: Cancel
    Question --> Closing: Ok, limited menu
    Question --> NameField: Ok, full menu
    NameField --> Open: cancel
    NameField --> NameField: accept with an empty name
    NameField --> Open: accept with a character that is not allowed
    NameField --> Closing: accept with a valid name
    Closing --> [*]: fade out, camera glide ends
```

The question is a message box with the buttons `sOk` ("Ok") and `sCancel` ("Cancel"). In the
full menu its text is `sRSMConfirm`, "Finish and name your character?" in `Skyrim.esm`; the
game's own default is "Are you sure you want to be this character?". In the limited menu it is
`sRSMFinishedWarning`, "Finished?", from `Dawnguard.esm`, and no name is asked.

The name field starts empty and has the focus. A valid name is not empty, and every character is in
the `validNameChars` list of `interface\fontconfig.txt`: digits, Latin letters with accents,
punctuation, and the space. Accepting it sets the player's name and sends
`SetNameText` again; then the menu fades out, the camera glides back to the stored pose, and
the menu closes when the glide ends. There is no second question: `sRSMNameWarning`
("Start game as %s?") is in the data, but nothing reads it, and nothing reads `sEnterName`
either.

While the field is up, the movie turns text mode on. Every keyboard key but the console key then
loses its mapped action. The mouse and the gamepad keep theirs:

| Input | Result |
| --- | --- |
| A letter key, `E` and `R` included | Types the letter, once however long it is held |
| Enter, a click on Accept, gamepad accept | Accept |
| Tab, a click on Cancel, gamepad cancel | Cancel |
| Esc | Nothing |

The field holds at most 26 characters. Backspace, Delete, and the arrow keys repeat after 0.3 s, then
every 0.05 s. An accept of an empty field does nothing. Any other accept fades the field out in 10
frames. With a character that is not allowed, the name is not set, and no message says so.

Every full menu asks the same way, the first or a later one. The limited mode is reset each time
the menu closes.
