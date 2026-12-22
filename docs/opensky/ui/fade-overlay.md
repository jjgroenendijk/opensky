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

A sleep and a fast travel wait under the black: the hours pass, or the travel starts, once the
fade out ends. The map closes the same way after Cancel. The skills menu opens the same way: it
joins the menu stack once the fade out ends.
