---
type: Subsystem
title: Quest flags
description: Which quest flags OpenSky acts on, and how it shows display names.
tags: []
---

# Quest flags

What the game does with each flag is on [the Skyrim page](../../skyrim/quests/flags.md).

## Display names

A display name shows in the crosshair prompt, the dialogue speaker name, every actor name
(the health bar, combat and magic notices), the item lists, the item card, and the enchanter's list.
The text is built at each read from the data that the quest stored for its run. That data changes
only when the game would clear its cached text, so both give the same name. An `<Alias=...>` tag of
an alias with `ALDN` shows the stored object's name, not the `MESG` text.
