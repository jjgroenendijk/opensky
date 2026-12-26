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
- A reference with the record flag `0x10000`, except an actor or a light, has near = 90,000 and
  far = 150,000. It appears inside 108,000 units and goes away beyond 132,000, times 80 / field of
  view.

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

Trees never fade, and neither does a base with the record flag `0x40`. A reference
whose own record or base record has the flag `0x8000` does not fade out with distance. It only fades
in, and its full model shows only inside the loaded cell grid.

The rules hold in this order: a tree or base flag `0x40`, then `0x8000`, then `0x10000`, then the
distances of any other object.

## Surface detail

The game keeps one number for each whole object, `v = d x (field of view / 80) / M / 7200`. All parts
of an actor share it. The size of the object does not matter. The fades below follow it in a straight
line, with no timer, and so do the [bones of a tree](../world/trees.md#bones).

- A reference with the flag `0x8000` on its own record or its base record, and an object with an M
  of 0 or less, use 0.2 in place of `(field of view / 80) / M`.
- A tree uses the M of an object.
- `v` stays 0 for the first-person body, for a base with the flag `0x40` that is not a tree, and for
  the land near the player.

### Decal shapes

A lit shape with a decal flag loses alpha: whole while `v` is at most 0.45, and gone from 0.5 on. The
two numbers come from `Skyrim_Default.ini`; the program's own values are 0.05 and 0.06. The shader
flag `No_Fade` stops this fade.

Example: with M = 5 and a field of view of 80 a decal begins to fade at 16,200 units and is gone at
18,000.

### Highlight and reflection

The highlight of every lit shape is whole while `v` is at most 0.09 and gone from 0.10 on. Between
them its strength is `(0.10 - v) / 0.01`. This scales the specular light of the sun and of point
lights, both lobes of the [anisotropic
highlight](surface-shading.md#anisotropic-highlight), the snow sparkles, and the strength of the
screen-space reflection.

The [environment map](surface-shading.md) of a shape with SLSF1 bit 7 fades in the same way. An eye
with only bit 17 keeps its reflection. `No_Fade` stops neither fade.

Example: an actor with M = 6 at a field of view of 80 keeps its whole highlight up to 3888 units, has
half of it at 4104, and none from 4320. At a field of view of 100 it has none at 4104. With the flag
`0x8000` the fade runs from 3240 to 3600 units, whatever the options are.

## The multiplier

M goes by the type of the base record, not by whether physics moves the object. It comes from the
player's fade distance options:

| Kind of base | Built-in | Low | Medium | High | Ultra |
| --- | --- | --- | --- | --- | --- |
| Actor | 6 | 5 | 7 | 9 | 15 |
| Item: scroll, armour, book, ingredient, misc item, weapon, ammunition, key, potion, hazard, soul gem, and a light that can be carried | 3 | 1.5 | 3 | 6 | 10 |
| Object: everything else, with containers and doors | 5 | 5 | 7 | 9 | 30 |

A reference with the flag `0x10000`, except an actor or a light, uses 1. With a multiplier of 0 or
less the object never fades.
