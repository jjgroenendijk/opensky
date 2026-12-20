---
type: Subsystem
title: Visual effect records in OpenSky
description: How OpenSky loads ADDN models, orders addon nodes, and limits the emitters of a master
  particle system.
tags: [format, plugin, rendering]
---

# Visual effect records

The `ADDN` and `RFCT` layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/visual-effects.md).

With `0x2`, OpenSky loads the model when it builds the node table, before the first cell.

## Node index table

OpenSky adds the nodes in load-order FormID order. That order is its own choice
([unverified values](../unverified-values.md#world-time-and-sound)).
