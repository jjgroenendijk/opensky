---
type: Game Behaviour
title: Body points
description: The eye, upper, middle, and lower points of an actor's body that sight, light, and aiming use.
tags: [game, ai, detection, combat, magic]
---

# Body points

The game uses four points on an actor's body, for [detection](detection.md) and for aiming. Three of
them are bones when the actor has its 3D loaded:

| Point | First choice | When that bone is missing: height above the feet |
| --- | --- | --- |
| Eye | The head bone | Eye height |
| Upper | The head bone | 0.85 × full height |
| Middle | The torso bone | 0.5 × full height |
| Lower | None | 0.15 × full height, always |

## The bones

The bones come from the race's body part data (`RACE` `GNAM`, a `BPTD` record), else from the
default record `0x00001D`. The game takes the `BPNT` node of the part with type 1 for the head and
type 0 for the torso. In the default record these are `NPC Head [Head]` and `NPC Spine2 [Spn2]`.

The bone's world place counts on all three axes. The animation, crouching, riding, and the scale are
already in it, so no factor is applied. For a rider these are the rider's own bones; no rule uses
the place of the mount.

A bone is missing when the actor has no loaded 3D, when the skeleton does not have the node, or when
that body part was cut off.

## The heights

```text
full height = (top - bottom of the bounding box) * full scale
```

The box is the one in the skeleton, else the object bounds of the `NPC_`. The [full
scale](../actors/actor-resolution.md#height) counts once.

The eye height is a different value:

- For the player, it is the height of the [third-person
  pivot](../camera/player-camera.md#the-third-person-pivot), 121 on the human skeleton, not scaled.
- For every other actor, creatures too, it is the height of the first-person camera node × that
  actor's full scale. The node is at 120.5 when the first-person skeleton is loaded, and 118 counts
  before that.

While the actor sneaks and does not swim, the heights are multiplied by 0.57, the eye height too.
The bones are not. A rider does not count as sneaking.

Example: the human box is 128 high. At scale 1, without bones, the upper point is 108.8 units above
the feet, the middle 64, and the lower 19.2.

## Who uses which point

- Light sampling uses the middle point.
- The observer's sight starts at its own eye point.
- The line-of-sight sweep tries the middle, the upper, and the lower point when the target is the
  player, when the target is the observer's combat target, or when the observer is the player. For
  any other pair it tries only the upper point. The detection state keeps which point it hit.
- An NPC aims arrows, and aimed and target-actor spells, by [its own rule](#the-aim-point-of-an-npc).
- A projectile that is launched outside such an aim, as from a hazard, goes to the middle point.
- Player auto-aim uses the point that the sweep recorded. With no fresh detection record it falls
  back to the actor's feet.
- A projectile that tracks a target in flight does so only during a kill camera. It uses the point
  that the shooter's sweep recorded, up to 2 s old. Past 1 s the game also asks for a new check.
  When it has no point, it uses the actor's feet.
- An object that is not an actor is aimed at in the centre of its bounding box.

## The aim point of an NPC

| What the NPC aims at | Point |
| --- | --- |
| Its current combat target, and the newest check had a clear line | The first point that the check hit |
| Its current combat target, and the newest check had no clear line | Middle |
| Its current combat target, which its combat group does not count as [noticed](detection.md#keeping-a-combat-target) | Middle |
| Another actor, and any actor when the NPC casts out of combat | Upper |
| An object that is not an actor | The centre of its bounding box |
| An actor, with a blast radius above 128 units, while the line of fire is not blocked | Lower |

Each check replaces the point of the one before, so an older clear line does not count. The blast
radius is the larger of the radius of the projectile's explosion and the area of the spell × 22.

Example: a bandit fights the player, who steps behind a low wall. The middle point is hidden and the
upper one is not, so the next arrow goes to the head. Behind a high wall no point is clear, and the
arrow goes to the middle.
