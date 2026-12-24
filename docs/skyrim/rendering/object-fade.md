---
type: Game Behaviour
title: Object fade
description: When the game shows and hides a placed object by its distance from the camera, how the
  alpha moves in time, and which fade distance multiplier each kind of record uses.
tags: [rendering, culling, fade]
---

# Object fade

The game hides a placed object that is far away for its size. The distance is a switch. The alpha
then moves in time, not with the distance.

## The distance

- d is the distance from the camera to the centre of the model's world sphere, and r is the radius of
  that sphere.
- x = d × (field of view / 80) / M, with the multiplier M below.
- far = min(8192 − r, 10 × r), and near = 0.6 × far. When near is below 500, near becomes 500 and far
  at least 1000. The 8192 comes from the 5 by 5 grid of loaded cells.
- An object of the sky cell has far = 150,000.

v is 1 while x is at most near, else 1 − (x − near) / (far − near).

```mermaid
stateDiagram-v2
    Hidden --> Shown: v above 0.7
    Shown --> Hidden: v below 0.3
```

Between the two values an object keeps its state. With near = 0.6 × far it appears inside 0.72 × far
and vanishes beyond 0.88 × far.

Example: r = 300, M = 5, and a field of view of 80 give far = 3000. The object vanishes beyond
0.88 × 3000 × 5 = 13,200 units and appears inside 10,800.

## The alpha

The alpha goes from 0 to 1 in 1.2 s and from 1 to 0 in 2.0 s, in a straight line. One frame changes
it by at most 0.1. An object that the previous frame did not test for drawing switches at once.

The fade multiplies the alpha of every lit shape and every effect shape of the model. At 0 the whole
object is skipped. The shader flag `No_Fade` does not stop this fade
([draw state](../formats/nif-materials.md#draw-state)).

Trees never fade, and neither does a base with the record flag `0x40`. A reference with distant LOD
does not go away with distance; it only fades in.

## The multiplier

M goes by the type of the base record, not by whether physics moves the object. It comes from the
player's fade distance options:

| Kind of base | Built-in | Low | Medium | High | Ultra |
| --- | --- | --- | --- | --- | --- |
| Actor | 6 | 5 | 7 | 9 | 15 |
| Item: scroll, armour, book, ingredient, misc item, weapon, ammunition, key, potion, hazard, soul gem, and a light that can be carried | 3 | 1.5 | 3 | 6 | 10 |
| Object: everything else, with containers and doors | 5 | 5 | 7 | 9 | 30 |

An object of the sky cell uses 1. With a multiplier of 0 or less the object never fades.
