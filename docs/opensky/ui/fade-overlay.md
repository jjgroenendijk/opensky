---
type: Subsystem
title: Fade overlay
description: How OpenSky draws the fades of loads, doors, sleep, the skills menu, the world map, and fast travel.
tags: [engine, fade, input, loading, menu]
---

# Fade overlay

The game's fades and times are on [the Skyrim page](../../skyrim/ui/fade-overlay.md).

## In OpenSky

OpenSky draws the door and load fades with the loading screen cover
([loading screens](loading-screens.md#timeline)), and the other cases with its own black fade.
`openskycli game state frame` shows `screenFade.open` while any of them is open, and `holdsInput`
while it drops the player's input. Wait opens no fade.

A fast travel waits under the black: it starts once the fade out ends. The hours of a sleep start with
the fade ([passing time](../world/sleep-wait.md#passing-time)). The map closes under the black after
Cancel. The skills menu opens the same way: it
joins the menu stack once the fade out ends.
