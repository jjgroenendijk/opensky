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

The clock moves in steps of 15 game minutes. Each step ages the [weather](../sky/weather.md) and
runs one script step with the new clock, so `OnUpdateGameTime`, `WaitGameTime`, and a weather change
can happen during a rest. Each step also ages active effects. After the last step, OpenSky refills
health, magicka, and stamina, and makes an autosave (`rest` or `wait`).

Without the movie, OpenSky draws a text panel: A and D change the hours, and Enter waits.
