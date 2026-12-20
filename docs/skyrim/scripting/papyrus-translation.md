---
type: Game Behaviour
title: Papyrus translation
description: How the game saves a running TranslateTo move, as extra data type 161 on the reference's
  change form.
tags: [engine, papyrus, rendering]
---

# Papyrus translation

## A move in a save

The game saves a running move with its reference, and the move goes on after a load. The save
keeps, as 4-byte little-endian floats:

| Part | Values |
| --- | --- |
| Start position | 3 |
| Start tangent | 3 |
| Start rotation, radians | 3 |
| Target position | 3 |
| Target tangent | 3 |
| Target rotation, radians | 3. The start rotation plus the short way round to the target |
| Speed | 1 |
| Max rotation speed | 1. A 0 is saved as the default cap |
| Progress | 1 |
| Rotation mode | `uint32`: 0 turns from the start to the target rotation along the move, 1 faces along the path, any other value turns nothing. `TranslateTo` always saves 0 |

In a `.ess` save this is extra data type 161 on the reference's change form. On load the game
rebuilds the move from these values and adds it back to its cell's moving references.
