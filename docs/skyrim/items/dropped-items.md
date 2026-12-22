---
type: Game Behaviour
title: Dropped items
description: Where a dropped item lands, for the player and for other holders, and how the player's
  drops fan out.
tags: [game, inventory]
---

# Dropped items

The player's drops and other holders' drops are placed by different rules. The size of an item
comes from its [object bounds](../formats/records.md#object-bounds): `r` is the item's 3D radius.
This holds for every carried type: `WEAP`, `ARMO`, `MISC`, `BOOK`, `ALCH`, `AMMO`, and a carried
`LIGH`.

## A drop by the player

1. A line starts at the player's look position, at eye height, and follows the look direction, up
   and down too.
2. The distance d is `fPlayerDropDistance` (100 units) times the player's scale.
3. A ray checks d + 2r units. When it is free, the item's middle is at d + r along the line. When
   it hits something, the middle is r units before the hit. That place is good only when its
   horizontal distance minus r is more than the player's own collision radius.
4. A sphere of radius r at that place must overlap nothing. No margin is added to r.

```mermaid
flowchart TD
    A[Place along the look direction] --> B{Free?}
    B -- yes --> P[Place the item there]
    B -- no --> C[Try 10 more directions to the right, at 0, 36, 72<br/>up to 324 degrees, all level at eye height]
    C --> D{One is free?}
    D -- yes --> P
    D -- no --> F["Place at the player's feet,<br/>raised by r, at most 64 units"]
```

The item is placed at that height. It falls from there when it has a moving Havok body.

### Several drops fan out

The first drop goes straight along the look direction. Later drops turn to the right, seen from
above. For each drop, let a = asin(min(1, r / distance)).

- The first drop uses the angle 0. After it the angle grows by its a.
- Each later drop first adds its own a, then uses the angle, then adds a again.
- So the step between two drops is a(last item) + a(this item). For equal items this is 2a.
- Past a full turn, 360 degrees is taken off.

The angle goes back to 0 in every update of the player, and when the camera changes between first
and third person. While a menu pauses the game there is no update. So the items dropped in one
visit of the inventory menu fan out, and a drop in the next visit starts straight ahead again.
Several script drops fan out only within one frame.

Example: three swords with a 3D radius of 40, dropped in one menu visit at distance 100. a is about
23.6 degrees. The swords land at 0, 47, and 94 degrees.

## A drop by any other holder

This holds for an NPC, a container, and any other reference, loaded or not:

- The place is the holder's position, plus 50 units along its forward axis and 30 units along its
  up axis. The full rotation of the holder counts.
- There is no test for free space, no turn, and no use of the holder's size or scale.
- The item gets the holder's rotation, its cell, and its worldspace.
- For an unloaded holder, the new reference is made at the holder's stored place. It has no 3D
  until that place loads.
- When a caller gives a place or a rotation of its own, that one is used as it is.
