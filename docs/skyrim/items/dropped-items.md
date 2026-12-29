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

The ray and the sphere are both on collision layer 46 (`L_DROPPINGPICK`), so they see the same
layers:

| Seen | Not seen |
| --- | --- |
| Living actors, with their body capsule and hit bodies (8, 30), but not the player's own | Loose items and weapons (4, 5) |
| Statics, moving statics, terrain, ground, trees, props (1, 2, 9, 10, 13, 17) | Dead bodies, and body parts without character collision (32, 33) |
| Traps, transparent parts, large debris, collision boxes, spells (3, 7, 14, 20, 26, 28, 35) | Triggers, small debris, projectiles, invisible walls, water (6, 11, 12, 19, 27) |
| A body with no layer named (0) | Gas traps, wards, stair helpers, avoid boxes (24, 29, 31, 34) |
| The layer "non-collidable" (15) | The zones and pick layers (22, 23, 25, 37, 39, 41, 42, 45, and 47 to 54) |

The other seen layers are 16, 18, 21, 36, 38, 40, 43, 44, and 46. The list is the `CNAM` list of the
`COLL` record with index 46 in `Skyrim.esm`. A body with the "no collision" flag is never seen,
whatever its layer.

So a drop may overlap a loose item or a corpse.

```mermaid
flowchart TD
    A[Place along the look direction] --> B{Free?}
    B -- yes --> P[Place the item there]
    B -- no --> C[Try 10 more directions to the right, at 0, 36, 72<br/>up to 324 degrees, all level at eye height]
    C --> D{One is free?}
    D -- yes --> P
    D -- no --> F["Place at the player's feet,<br/>raised by r, at most 64 units"]
```

The item is placed at that height. It falls from there when it has a moving Havok body. An item
without a moving body is put at exactly the same place.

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

## Arrows and bolts on the ground

The model of an `AMMO` holds a loose arrow and a quiver with 4 to 7 more arrows, under the node
`ArrowQuiver`. The count of the reference decides what shows, at the moment its model is loaded. No
count means 1. This holds for a pile placed in the editor and for a dropped one.

| Count | Shown | Body |
| --- | --- | --- |
| 1 | The loose arrow. The whole `ArrowQuiver` branch is removed | The small box of the arrow |
| n, 2 or more | The quiver, the loose arrow, and the shapes `Arrow1` to `Arrow(n-1)` | The bigger one of the quiver. The body on the root node is removed |

From a count of 20 on no shape is removed. Example: `ironarrow.nif` has five such shapes, so a pile
of three shows the quiver, the loose arrow, and two in the quiver, and a pile of six or more looks
full.

The loose bolt of a crossbow hangs with its body on a child node, not on the root, so that small body
stays with a count of 2 or more.

## An item with no model

An item whose record names no model still leaves its holder. A reference is made at the drop place,
with no body, so nobody can see it or pick it. The game does not delete it.

Only a kind of thing that can have no world object at all stays with its holder. Then the "no 3D"
message is written.

## Which reference comes back

When an item is picked up, its reference is kept only when it is persistent (record flag `0x400`):
the plugin says so, an alias or a script variable holds it, an update timer runs on it, or it came
out of an inventory before. A script on the item alone does not keep it: [the script moves to the
item](../scripting/script-lifetime.md#a-scripted-item). A drop always makes the reference
persistent. A drop of such a copy brings the same reference back at the new place. In all other
cases the drop makes a new reference.

Example: a plain sword on a table is a new reference after its first pick-up and drop. After that,
the next pick-up and drop keep the reference.

Both ways the copy takes its owner, health, charge, enchantment, poison, custom name, soul,
remaining light time, alias data, count, and scale. Ammunition and staves come back at normal size.
The lock and the parent links are lost. Health (`XHLP`) is a quality factor, 1 without data. Above 1
the item is tempered. It has no link with destruction damage, which an inventory does not keep.

The copy's owner goes with it. A copy without an owner gets the dropper's base record as its owner
when the dropper trespasses in an owned cell, or when the dropper is a person whose sex gives the
item another [world model](../formats/armor.md).

## A drop by any other holder

This holds for an NPC, a container, and any other reference, loaded or not:

- The place is the holder's position, plus 50 units along its forward axis and 30 units along its
  up axis. The full rotation of the holder counts.
- There is no test for free space, no turn, and no use of the holder's size or scale.
- The item gets the holder's rotation, its cell, and its worldspace.
- For an unloaded holder, the new reference is made at the holder's stored place. It has no 3D
  until that place loads.
- When a caller gives a place or a rotation of its own, that one is used as it is.
