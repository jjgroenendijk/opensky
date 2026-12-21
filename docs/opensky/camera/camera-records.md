---
type: Subsystem
title: Camera records in OpenSky
description: How OpenSky builds the camera path tree and answers the VATS conditions of a kill camera.
tags: [format, plugin, camera]
---

# Camera records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/camera-records.md).

## The tree

OpenSky rebuilds the tree once, when the store is built:

1. Each node goes under its parent. A node whose parent is null, or names a record that is
   not in the store, is a root. The second kind is also counted as an orphan.
2. Siblings are ordered by following the previous-sibling links from the sibling whose
   link is null. A group with more than one such start, or with a loop, is counted as a
   broken chain and keeps file order for the nodes the chain does not reach.
3. A node that no root reaches sits on or below a parent cycle. It is counted as
   unreachable. No walk follows a link twice, so a cycle never hangs.

A `CPTH` `SNAM` shot that resolves to no `CAMS` is counted as dangling.

### Condition functions

No source documents what the VATS functions return, so OpenSky reads it from the comparisons the
vanilla paths make:

| Index | Creation Kit number | Function | OpenSky returns |
| --- | --- | --- | --- |
| 407 | 4503 | `GetVATSValue` member 4 | Units from attacker to target |
| 407 | 4503 | `GetVATSValue` other members | 1 when the member equals parameter 2 |
| 515 to 518 | 4611 to 4614 | `GetVATSRightAreaFree`, `Left`, `Back`, `Front` | Units of free room on that side |
| 522, 523 | 4618, 4619 | `GetVATSRightTargetVisible`, `Left` | 1 when that side has 150 units of room |

For a kill, the coordinator fills these facts:

- Action: 4 (ranged) with a bow or crossbow, else 1 (one-hand melee). Projectile type 6
  (arrow) with a bow or crossbow.
- For a spell kill cam that follows a cast projectile: action 3, the spell's delivery and
  casting type, and the projectile type of its `PROJ`.
- Weapon and weapon type: the first weapon the player has equipped.
- The room on a side is how far the camera collision probe moves from the attacker's chest
  in that direction, up to 512 units.

With these facts, a bow kill on the real install picks `PlayerActionShot01RBasic02` and plays its
shoot, fly, and hit stages.
An aimed missile spell kill at 130 or 900 units picks a path with shots, not an `Exit` path.

Other functions:

| Index | Creation Kit number | Function | OpenSky |
| --- | --- | --- | --- |
| 36 | 4132 | `MenuMode` | Evaluated: 1 while a menu is open |
| 69 | 4165 | `GetIsRace` | Evaluated from the target's race |
| 313 | 4409 | `GetPairedAnimation` | Evaluated: 1 while the actor plays a paired animation |
| 391 | 4487 | `IsPC1stPerson` | Evaluated from the player's camera mode |
| 594 | 4690 | `GetIsFlying` | Evaluated from the actor's flight state |
| 675 | 4771 | `GetGraphVariableInt` | Evaluated from the actor's behaviour graph |
