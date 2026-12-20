---
type: Subsystem
title: Actor value names
description: "How OpenSky matches actor value names and answers every index of the table."
tags: [engine, actors, conditions, papyrus]
---

# Actor value names

The game's names and the index table are on [the Skyrim
page](../../skyrim/progression/actor-value-names.md). One table serves both a `CTDA` parameter and a
Papyrus native.

## The table

OpenSky copies xEdit's table as is. A table that renumbered around a gap would put every
later index one off.

## Matching names

OpenSky's own lookups match a name with every character that is not a letter or digit removed,
and the rest in lower case. So xEdit's `One-Handed` and `OneHanded` are one name.

Three vanilla `AVIF` records use an older vocabulary in their editor IDs. Those three are mapped,
through a separate lookup that only [actor value information](actor-value-information.md) uses.

## Names in scripts

OpenSky maps the script names that differ from xEdit's spelling in more than spaces.

## Every index answers

Every entry in the table is stored ([actor value store](actor-value-store.md)). So the only
miss left is an index outside the table. A condition reports it as a false with a reason and a tally
bucket. A Papyrus native reports a failure and returns the call's declared default.

A value nothing authored reads 0, a skill reads the skill floor, and `Shout Recovery Mult` reads

1. UESP gives 1.0 as its base (<https://en.uesp.net/wiki/Skyrim:Fortify_Shouts>), and a
Fortify Shouts effect lowers it from there ([shouts](../magic/shouts.md)).

All of the `Skyrim.esm` `GetActorValue` and `GetActorValuePercent` conditions resolve their
parameter.
