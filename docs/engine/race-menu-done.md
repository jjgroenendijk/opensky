---
type: Subsystem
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
    NameField --> Closing: accept with a valid name
    Closing --> [*]: fade out, camera glide ends
```

The question is a message box with the buttons `sOk` ("Ok") and `sCancel` ("Cancel"). In the
full menu its text is `sRSMConfirm`, "Finish and name your character?" in `Skyrim.esm`; the
game's own default is "Are you sure you want to be this character?". In the limited menu it is
`sRSMFinishedWarning`, "Finished?", from `Dawnguard.esm`, and no name is asked.

The name field starts with the name the menu was opened with. A valid name is not empty, and
every character is in the font's set. Accepting it sets the player's name and sends
`SetNameText` again; then the menu fades out, the camera glides back to the stored pose, and
the menu closes when the glide ends. There is no second question: `sRSMNameWarning`
("Start game as %s?") is in the data, but nothing reads it, and nothing reads `sEnterName`
either. The Done key does nothing while the name field is up.

Every full menu asks the same way, the first or a later one. The limited mode is reset each time
the menu closes.

OpenSky checks only that the name is not empty after trimming spaces. `state menu` shows the
step as `raceMenu.doneStep`: `question` or `name`.
