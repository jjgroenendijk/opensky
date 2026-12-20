---
type: Subsystem
title: Body part data in OpenSky
description: How OpenSky checks BPTD node names and uses body parts in hits.
tags: [format, plugin, actor]
---

# Body part data in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/body-parts.md).

## Skeleton nodes

OpenSky checks each `BPNN` name against the string table of a skeleton mesh, without case, as a
hit or a miss. A miss is reported, never a crash.
