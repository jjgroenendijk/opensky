---
type: Subsystem
title: Actor records in OpenSky
description: How OpenSky reads the actor records and uses their fields.
tags: [format, plugin, actors, achr, npc, leveled, template, race, class, facegen]
---

# Actor records in OpenSky

The record layouts are on [the Skyrim page](../../skyrim/formats/actors.md).
[Actor resolution](actor-resolution.md) explains how OpenSky combines the records into a
rendered actor.

## NPC_

OpenSky uses the `DNAM` calculated health, magicka, and stamina only to check its derivation,
never as input.

## RACE sections

OpenSky walks the fields of a `RACE` in order and tracks the current section and sex.

OpenSky keeps `TINL` as a number and does not check it.

## NPC_ details

For the far-away model (`ANAM`), OpenSky treats every persistent actor in a worldspace as one of
the persistent cell, and measures from the camera to the actor's feet once a frame, after the
vehicles move.
