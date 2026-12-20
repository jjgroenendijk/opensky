---
type: Subsystem
title: Conditions (CTDA) in OpenSky
description: How OpenSky decodes CTDA conditions and answers them.
tags: [format, plugin, conditions]
---

# Conditions (CTDA) in OpenSky

The payload layout is on [the Skyrim page](../../skyrim/formats/conditions.md). How OpenSky
answers a condition is on [condition evaluation](conditions.md). The functions it
answers are on [condition functions](condition-functions.md).

`ConditionFunctionNames` holds the xEdit function names, and a test checks that every registered
function uses the same name.

The decoder keeps both parameter words raw, because the function decides their type. OpenSky
trusts the `CTDA` fields it finds, not the `CITC` count.

## Decode rules

Mods can contain bad data, so the decoder skips instead of failing:

- A `CTDA` that is not 32 bytes is skipped. The other fields still decode.
- Operator 6 or 7 and a run-on type above 7 are kept as unknown values.
- A `CIS1` or `CIS2` whose `CTDA` was skipped is dropped.
- A `CITC` of the wrong size is ignored.
- The reference word at offset 24 is never checked.
