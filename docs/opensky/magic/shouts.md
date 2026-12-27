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

## The voice cast

The player's shout and an NPC's shout keep their own clocks, and share the graph's answers, the
[voice actions](../../skyrim/magic/shouts.md#voice-actions), and the breath. The coordinator never
raises a graph event by name. It asks for an action, and the adapter raises the event of the idle
that the action's tree picks for that body. When no idle passes, or the graph has no such event, the
release has failed, and the adapter tells the coordinator to drop the shout.

A Shout package starts its shout once and then asks every 0.1 s how it goes. A package that stops
asking for a second has ended, so its shout is forgotten and the next package starts afresh.
`openskycli game state actors` shows the cast of each actor under `voice`.

## Rumble

The frequency setting is used as the strength, which is OpenSky's reading.
`openskycli game state player` shows the last rumble under `lastRumble`, with its `cause`
(`shout` or `weapon`), and the sound motors under `soundRumble`. Weapons and sounds rumble too
([sound mix](../audio/sound-mix.md#rumble)).
