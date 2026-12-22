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

For flag bit 12 (effects persist), OpenSky ties the art and the shader to the `MGEF` and removes
them once no active effect of it is on the target. An effect that changes no actor value has no
active effect in OpenSky, so its art and shader run for the duration instead. The sound runs for the
duration.

## SPEL and SCRL

OpenSky keeps both xEdit names for bit 20.

## Spell cost

OpenSky truncates each effect, then sums.
