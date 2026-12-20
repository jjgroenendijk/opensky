---
type: Game Behaviour
title: Sky, music, and map marker values seen in the reference game
description: How to read the game's sky vectors and cloud value pairs, which map markers a
  teleport to a marker finds, and what a location record lacks.
tags: [reference, sky, music, map, location]
---

# Sky, music, and map marker values seen in the reference game

## Sky vectors and clouds

Vectors use the game's axes: +Y is north and +Z is up. None of the cloud value pairs moved
over 5 seconds in clear weather (observed 2026-11-05), so the cloud scroll is not among them.

## Map markers and locations

A teleport to a map marker finds markers the player has not discovered too. About 30 moves
in a row crashed the game once (2026-11-06).

The game keeps no editor IDs for locations.
