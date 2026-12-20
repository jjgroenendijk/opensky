---
type: Subsystem
title: Armor records in OpenSky
description: How OpenSky draws armour, skin textures, and equip locks.
tags: [format, plugin, actors, armor, outfit]
---

# Armor records in OpenSky

The record layouts are on [the Skyrim page](../../skyrim/formats/armor.md).
[Actor resolution](../actors/actor-resolution.md) explains how OpenSky picks and draws the parts.

OpenSky lays the wearer's skin texture set over every skin-tint shape (shader type 5) the actor
draws, by the rules in "Skin texture" on the Skyrim page. For a one-entry swap list it draws the
`NAM0`/`NAM1` set.

OpenSky keeps the equip locks in the save.
