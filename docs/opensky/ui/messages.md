---
type: Subsystem
title: Messages, notifications, and help messages
description: How OpenSky times notifications, draws them in the HUD movie, saves help message state,
  and drives the message box and help menu movies.
tags: [engine, ui, scripting]
---

# Messages, notifications, and help messages

The game's rules for messages are on [the Skyrim page](../../skyrim/ui/messages.md).

## Notifications

A notification shows for 3 seconds when the record has none. At most 3 show at once. Later ones wait
in order and show as earlier ones leave. The same line posted twice in one frame shows once, because
two scripts that react to one event often post the same text. The timing and the limit of 3 are
OpenSky's choice; no source gives the game's.

OpenSky draws a notification by calling `ShowMessage` on the HUD movie, and a help message by
calling `ShowTutorialHintText`. The argument shapes come from the movie's own function
parameters, which the HUD real-data test records.

Notifications and help messages use real time. They keep counting while a menu pauses the
world.

## Help messages

The count of times shown and the done flag per event are saved in the [`HELP` save
chunk](../formats/save-world-chunks.md), so a done tutorial stays done after a load. OpenSky reports
the `Jump`, `Sneak`, and `Activate` events from their keys, and the `Look` event when the pointer
turns the view.

## Message boxes

OpenSky calls the movie's callbacks in the order on the Skyrim page. The keys stay with OpenSky,
which moves the movie's focus to the highlighted button so the movie draws the highlight.

The movie always draws the box when it can play. While it loads, nothing shows. When it cannot
play, because there is no install or the movie fails, OpenSky draws the box as overlay text. This
fallback is permanent: a script that waits for a button must always get a box the player can
answer.

## Help topics

OpenSky answers `GetButtonFromUserEvent(event)` with the key bound to that control.
