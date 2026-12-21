---
type: Subsystem
title: Loading screen records
description: How OpenSky picks an LSCR loading screen for a destination.
tags: [format, plugin, ui]
---

# Loading screen records

The record fields and the game's selection rules are on
[the Skyrim page](../../skyrim/formats/loading-screens.md). How a screen shows during a
transition is on the [loading screens](loading-screens.md) page.

OpenSky picks a screen by these rules, with the no-repeat option off. A session start counts as
"before a game is loaded". The later tips come from the same candidates as the screen. OpenSky adds
these choices:

- The conditions run on the player.
- While the screen is chosen, the player's current location is the destination's `XLCN`
  location, not the location being left. A tip about Whiterun should show on the way into
  Whiterun.
- `ConditionDataResolution` gives the conditions the location store and the form lists, so
  `GetInCurrentLocation`, `GetInCurrentLocAlias`, `LocationHasKeyword`, and form-list
  conditions can pass.
