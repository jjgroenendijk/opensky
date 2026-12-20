---
type: Subsystem
title: Shouts
description: Where OpenSky keeps the player's shout state, and how it reads the rumble settings.
tags: [engine, magic, shouts, behaviour-graph, perks]
---

# Shouts

The game's shout rules are on [the Skyrim page](../../skyrim/magic/shouts.md).

## What the player knows

The Papyrus shout natives keep the player's words and shouts in the script state ([script
state](../scripting/papyrus-script-state.md#words-and-shouts)).

## Rumble

The frequency setting is used as the strength, which is OpenSky's reading.
`openskycli game state player` shows the last rumble under `lastRumble`, with its `cause`
(`shout` or `weapon`), and the sound motors under `soundRumble`. Weapons and sounds rumble too
([sound mix](../audio/sound-mix.md#rumble)).
