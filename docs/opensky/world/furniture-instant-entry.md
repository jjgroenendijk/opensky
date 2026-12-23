---
type: Subsystem
title: Furniture instant entry
description: How OpenSky puts arriving actors into their furniture at once, and links the graph of the furniture.
tags: [engine, furniture, actors]
---

# Furniture instant entry

The game's instant entry is on [the Skyrim page](../../skyrim/world/furniture-instant-entry.md).

When cells load, each arriving actor whose running step is a Sit, a Sleep, or a sandbox on its way
to a seat or a bed is put into it at once. The actors of the player's own cell get this only with
the player's arrival in a new interior or worldspace, or after a load. An actor that a script
enables beside the player walks to its seat.

OpenSky passes each event that reaches an actor's effect graphs to the graph of the furniture
the actor uses, a seat or a perch, until it stands up.
