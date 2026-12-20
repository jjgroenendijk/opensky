---
type: Subsystem
title: Pickpocketing
description: Where OpenSky reads a pickpocket rule from its own data or its own reading.
tags: [inventory, crime, skills]
---

# Pickpocketing

The game's rules are on [the Skyrim page](../../skyrim/crime/pickpocket.md).

## Stats

The split of the two stats is OpenSky's reading of the wiki: "Items Pickpocketed" goes up by one for
each success, and "Pockets Picked" at the first success after the pockets open.

## The refusal

The day of the catch is a script-state value on the target, so a save keeps it. Beside it the
target keeps the crime faction the catch was charged to.

OpenSky forgets the catch for a calm effect delivered from self with an area, on any
actor but the caster.
