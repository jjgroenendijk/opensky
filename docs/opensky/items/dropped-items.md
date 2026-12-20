---
type: Subsystem
title: Dropped items
description: How OpenSky finds the clear space for a dropped item with a sphere sweep.
tags: [engine, inventory]
---

# Dropped items

The game's rules are on [the Skyrim page](../../skyrim/items/dropped-items.md).

OpenSky finds the clear space with a sphere sweep. A sphere of radius `r` moves from below the
camera toward the drop point, and the item stops where the sphere first meets a wall.
