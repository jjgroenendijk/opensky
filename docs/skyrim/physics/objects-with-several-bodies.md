---
type: Game Behaviour
title: Objects with several bodies
description: Which body of a placed object moves its reference, what scripts see, what a save keeps of each part, and which mass a push or a grab uses.
tags: [game, world, physics, havok, save]
---

# Objects with several bodies

Some placed objects hold several moving bodies, with or without joints between them. Examples are a
flour sack of two halves, a shop sign that hangs from a fixed post, and four grilled leeks on a
plate. A moving body is one that is not [fixed or
keyframed](../formats/nif-rigid-body.md#fixed-keyframed-or-moving).

Joints hold the parts together ([constraints](../formats/nif-rigid-body.md#constraints)). Without
joints, each body moves on its own. All bodies of one reference share one collision group, so the
parts do not collide with each other.

## The body that moves the reference

At most one body, the driver, moves the reference. The game chooses it once, when the object enters
physics:

```mermaid
flowchart TD
    A{The root node has a<br/>collision object?} -- yes --> B[Choose it]
    A -- no --> C{A direct child of the<br/>root has one?}
    C -- "yes, first in file order" --> D[Choose it]
    C -- no --> N[No driver]
    B --> E{Is its body moving?}
    D --> E
    E -- yes --> F[It is the driver]
    E -- no --> N
```

- Nodes below the direct children never count. When the chosen body is fixed, no later one takes
  over.
- With no driver, the reference stays at its placed position and angles. The moving parts move only
  their own nodes.
- A driver on a child keeps the child's place in the file as a fixed offset, and the whole model
  follows it: reference pose = body pose × inverse of the child's pose in the file.
- Every other body moves only its own node.

Each frame the game compares the driver with its node. When the position differs by more than 0.01
units on an axis, or an element of the rotation matrix by more than 0.001, the reference gets the
new position and all three angles, and moves to the cell it is now in. When that cell is not loaded,
the position is put back and the body becomes keyframed.

Scripts and distance tests, such as the reach of an activation, use the position of the reference
and never the separate parts.

| Object | What they see |
| --- | --- |
| Flour sack | The pose of its first half, less the offset of that half |
| Hanging sign, with a fixed post | The placed position, always |
| Cart | The pose of the carriage, which is on the root node |

Example: the first half of a flour sack lies at (17, 0, 4.7) in the file, turned 180° about Z. The
sack is placed at (1000, 2000, 50), so this half starts at (1017, 2000, 54.7). It comes to rest at
(1020, 2000, 51.7) with no other turn. The reference is then at (1003, 2000, 47). If the half had
also turned a quarter turn from +X towards +Y, the offset would turn with it: the reference is at
(1020, 1983, 47) with a Z angle of 270°, because game angles run clockwise.

## What a save keeps

The physics state of an object is saved only when its reference is marked as moved by physics. These
set the mark, but never while a save loads:

- The driver moved by more than the limits above.
- A resting island wakes up. Every reference with a moving body in it is marked. So a sign that was
  hit is marked, although its reference did not move.
- The player grabs it, or Telekinesis holds it.
- A script changes its motion type.

| Stored | For which bodies |
| --- | --- |
| Position and rotation | Every body, in the order of the node tree. A body on the root is left out, because its pose is that of the reference |
| Linear and angular velocity | Only bodies that are awake |
| Awake, or keyframed by the game | Every body, but only when the bodies differ |

After a load, or when an unloaded cell comes back:

- Each part stands at its own saved pose, and the bodies that were awake get their velocities back.
- A part that was saved 4,096 units or more from the reference is not placed.
- When the number of bodies in the model differs from the save, the whole block is ignored. The
  parts then stand as in the model, at the pose of the reference.
- An object without the mark returns to the pose of the model.
- A broken joint is whole again. Nothing about joints is stored.
- Behind a loading screen, the [settling](rest.md#when-the-game-puts-bodies-to-rest-itself) then
  runs.

Each save also cleans up. When the cell is unloaded and was not visited for more than 24 game hours,
an object that only physics moved goes back to its editor place. An object that a script moved, or
that the game keeps persistent, is left alone.

## Pushes and the mass they use

No rule adds up the masses for a push. The joints pass a push on to the other bodies.

| Cause | Bodies pushed | Mass used |
| --- | --- | --- |
| [The player walks into it](dynamic-bodies.md#the-players-shove) | The touched body | That body alone |
| Melee hit, bash, projectile | The touched body, at the contact point | That body alone |
| Explosion, cone spell | Each moving body in the area, separately | Each body alone |
| `ApplyHavokImpulse` | Every body, each with the same impulse | None |

The [grab](grab.md) rules look at different bodies for the limit, the spring, and the run.
