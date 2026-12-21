---
type: Subsystem
title: Random teleport doors
description: How OpenSky stores the links of random teleport doors and which values it chose without a source.
tags: [engine, doors, cells, travel]
---

# Random teleport doors

The game's rules are on [the Skyrim page](../../skyrim/world/random-doors.md).

- A link is stored on both doors and kept in the save, so both doors lead to each other from then
  on.
- The link of the used door also keeps the index of the destination it used. When the linked door
  no longer exists, the door searches again and tries that destination last.
- The random choices use a seed made from the door and the world state, so the same game picks the
  same door again.
- The failure message is one HUD notification line.
