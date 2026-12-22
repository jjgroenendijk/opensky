---
type: Subsystem
title: Dropped items
description: How OpenSky finds the free place for a dropped item, and where a drop by an NPC or a
  container goes.
tags: [engine, inventory]
---

# Dropped items

The game's rules are on [the Skyrim page](../../skyrim/items/dropped-items.md).

## The player

`PlayerDropRule` takes the look of the player and asks the world two questions, so a test can
answer them without a world:

- How far does a ray from the eye go? The nearest of the collision, the land, and the bodies of
  the actors answers.
- Does a sphere of the item's 3D radius overlap anything? The same three answer.

`DropObstacles` leaves out the shapes that a drop passes through. It reads the Havok
layer that the mesh gives to a body. A shape without a layer counts as a wall. The bodies are the
capsule and the hit bodies of each living actor but the player.

The item's whole radius counts. Only the rounding error of the number type is taken off, because
an item that stops exactly against a wall would else count as inside it.

The runtime keeps one number between drops: the angle that the last drop left. The player's own
update clears it. That update does not run in a menu, so the drops of one visit to the inventory
menu fan out.

## Any other holder

`DropObject` on an NPC, a container, or another reference puts the item beside the holder. A live
actor drops from where it stands now. A holder whose cell is not loaded drops at its stored place.
The new reference is then in that cell, and appears when the cell loads.
