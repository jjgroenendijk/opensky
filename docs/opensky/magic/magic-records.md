---
type: Subsystem
title: Magic records
description: How OpenSky reads MGEF, SPEL, and SCRL, and prices a spell.
tags: [format, esm, magic, record]
---

# Magic records

The record layouts and the cost formula are on [the Skyrim page](../../skyrim/formats/magic-records.md).

## MGEF

The combat AI rules for the script-effect AI score are on [AI spell use](../ai/ai-spell-use.md).
The Accumulate Magnitude behaviour of flag bit 30 is on
[magic archetypes](archetypes.md#actor-values).

For flag bit 12 (effects persist), OpenSky keeps the art and the shader for the duration, and
keeps the sound until the duration ends.

## SPEL and SCRL

OpenSky keeps both xEdit names for bit 20.

## Spell cost

OpenSky truncates each effect, then sums.
