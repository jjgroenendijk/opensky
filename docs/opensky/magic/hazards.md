---
type: Subsystem
title: Hazard records in OpenSky
description: How OpenSky launches, places, and shows hazards.
tags: [format, plugin, magic]
---

# Hazard records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/hazards.md).

OpenSky follows the launch rules. Its spell entries carry the dual-cast scale already, so the
passed area and duration need no extra factor.

A placed `PHZD` or `PGRE` is a reference of its cell, like a `REFR`, so its scripts,
its enable parent, and its initially disabled flag work as for any reference. A placed `PHZD`
draws its `HAZD` model at its `XSCL` scale; the scale does not change its radius.

## Looks

OpenSky follows the [Skyrim page](../../skyrim/magic/hazard-looks.md). The hazard runtime decides which
hazards live. Each frame the effects compare that list with the looks they show:

- A new hazard gets a look: its model is drawn as an effect with its own particles, its light and
  its sound start.
- A spawned hazard that is gone keeps its look until its graph ends or 3 s pass. The runtime has
  dropped it already, so it hits nobody.
- A placed hazard that is gone loses its look at once.
- When a graph gives `EndAnim`, the effects tell the runtime to drop the hazard.

The shared particles of an effect that ended stay in the draw list without births until the last one
dies. This holds for spells and flames too.

`openskycli game state destruction` lists the live hazards with the particles each one shows.

## Links

The hazard store resolves the `DATA` spell, light, impact data set, and sound, and the
`MNAM` image-space modifier, relative to the plugin that holds the hazard. A link that
resolves to an identity no indexed record has is counted as dangling.
