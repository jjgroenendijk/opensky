---
type: Subsystem
title: Sleep and wait
description: How OpenSky passes time for the wait and rest menus, and the order in which it checks the refusals.
tags: [engine, menu, time]
---

# Sleep and wait

The game's rules are on [the Skyrim page](../../skyrim/world/sleep-wait.md).

`openskycli game debug rest <hours> [--sleep]` passes time the same way without the
menu and without its refusals.

## Refusals

OpenSky checks the refusals in the order of the table on the Skyrim page. The order of the first two
rows is OpenSky's reading.

## Passing time

`SleepWaitMenuCoordinator` counts the hours down with `RestCountdown` while its menu stays open. It
moves the movie's slider with the movie's own `modifySliderValue`. Cancel during the count closes the
menu early. `StartCombat` against the player calls `stopRest()`, and the next step that is due closes
the menu.

Each step moves the clock, updates the
[other actors](../actors/unloaded-actors.md#time-skips), ages the [weather](../sky/weather.md), and
ages the player's active effects. At the end one script step runs with the new clock, for
`OnUpdateGameTime` and `WaitGameTime`, and the actors go back to their loaded movement.

Without the movie, OpenSky draws a text panel: A and D change the hours, and Enter waits.
