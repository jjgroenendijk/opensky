---
type: Subsystem
title: Material types
description: How OpenSky reads MATT records, the material hash, and the parent walk.
tags: [format, plugin, collision, audio, material]
---

# Material types

The fields of the record and the hash rule are on [the Skyrim page](../../skyrim/formats/material-type.md).

OpenSky reads `EDID`, `MNAM`, `PNAM`, `HNAM`, `BNAM`, and `FNAM`. Steps are described on the
[steps](../../skyrim/physics/ground-and-water-contact.md#steps) page.

An impact lookup that finds no `IPCT` for a material tries its parent, then the parent's
parent, and so on. The walk has no depth limit. A loop ends it at the first
repeated material.

The unit tests pin 32 pairs of name and hash.

OpenSky never guesses a material name. It hashes the `MNAM` it reads.

If two materials have the same hash, the record order decides. A hash that no material
matches gives no material. Such a surface uses the fallback.
