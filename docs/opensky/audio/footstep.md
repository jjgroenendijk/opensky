---
type: Subsystem
title: Footstep records in OpenSky
description: How OpenSky resolves footsteps and impacts from FSTP, FSTS, IPDS, and IPCT records.
tags: [format, plugin, audio, footstep]
---

# Footstep records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/footstep.md).

If the `XCNT` counts do not match the FormIDs present, each list takes what is left, and extra
FormIDs are dropped. A broken set costs the actor its footsteps, not the load.

If the `IPDS` table has no pair for the material, OpenSky tries the material's parent, then the
parent's parent, along the `MATT` chain ([material type](../physics/material-type.md)). If
there is no material (for example the player is in the air), or no material in the chain
has a pair, OpenSky uses the set's most common impact. Ties go to record order. For
a set where every entry is the same, which UESP calls "generally the same for all", this is
exactly that impact. For the vanilla humanoid sets, it is the solid stone impact.

A duration of 0 keeps the impact model's own lifetime. A bash that strikes no block uses the
race's `NAM4` as the struck material.

`openskycli footstep` shows these records.
