---
type: Subsystem
title: Hazard records in OpenSky
description: How OpenSky launches and places hazards.
tags: [format, plugin, magic]
---

# Hazard records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/hazards.md).

OpenSky follows the launch rules. Its spell entries carry the dual-cast scale already, so the
passed area and duration need no extra factor.

A placed `PHZD` or `PGRE` is a reference of its cell, like a `REFR`, so its scripts,
its enable parent, and its initially disabled flag work as for any reference. A placed `PHZD`
draws its `HAZD` model at its `XSCL` scale; the scale does not change its radius.

## Links

The hazard store resolves the `DATA` spell, light, impact data set, and sound, and the
`MNAM` image-space modifier, relative to the plugin that holds the hazard. A link that
resolves to an identity no indexed record has is counted as dangling.
