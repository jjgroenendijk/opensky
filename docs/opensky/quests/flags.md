---
type: Subsystem
title: Quest flags
description: Which quest flags OpenSky acts on, and how it shows display names.
tags: []
---

# Quest flags

What the game does with each flag is on [the Skyrim page](../../skyrim/quests/flags.md).

## Display names

A display name shows in the crosshair prompt, the dialogue speaker name, and every actor name
(the health bar, combat and magic notices). The text is built at
each read and cached only with the actor names. An `<Alias=...>` tag of an alias with `ALDN`
shows the stored object's name, not the `MESG` text.
