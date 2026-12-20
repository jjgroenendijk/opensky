---
type: Subsystem
title: Actor values
description: "How OpenSky derives actor value baselines: the record and runtime split, the spread rule, the checks, and the resistance cap."
tags: [engine, actors, gameplay, stats, health, magicka, stamina, resistances, skills]
---

# Actor values

The game's rules are on [the Skyrim page](../../skyrim/progression/actor-values.md).

- [Actor value store](actor-value-store.md): damage, modifiers, script writes,
  regeneration, the HUD bars, and saving.
- [Actor value names](actor-value-names.md): how a condition index and a Papyrus name find
  the same value.
The record side is read-only and built once per load order. The runtime side is mutable and knows
nothing about records: it asks for a baseline and never derives one itself. Inventory uses the same
split.

## Health, magicka, and stamina

A negative offset can be larger than a small race base. The result stops at zero. The game has no
negative maximum, and one would break every fraction the HUD asks for.

## Sharing out the level points

Where UESP and the Creation Kit differ on a tie, OpenSky follows UESP, which calls its rule the
exact method. Every point is handed out, so the three results always add up to the points available.
A class with no weights shares nothing, instead of dividing by zero and putting a NaN into an
actor's health.

## How the formula was checked

`openskycli actor values --npc <formid-or-edid>` prints one actor's derivation with the record each
input came from. `--race <formid-or-edid>` prints one race's starting attributes, regeneration
rates, and derived table.

## The other values

An actor with no record behind it, such as a summon, reads 0 for mass and carry weight and 100 for
speed. That is a known gap.

## Resistances

The cap is an OpenSky constant, not a game setting.

Reading 40 armor as 40% resistance would be wrong, so the percentage query refuses `Damage Resist`.
