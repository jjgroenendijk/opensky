---
type: Game Behaviour
title: Cape cloth
description: How the Vampire Lord's cape moves as cloth - which armour starts it, the pinned vertices, the edge constraints, the step, gravity, and the body and calf collision.
tags: [engine, actors, animation, cloth]
---

# Cape cloth

The Vampire Lord's cape is the one piece of cloth in the vanilla game. It is not driven by
bones. A simple Verlet solver moves its vertices each frame. Verlet integration keeps the
position of the last frame and moves each point by the difference, so the speed needs no
separate store.

## What starts it

The default object "Verlet Cape" (`DOBJ` code `AIVC`) names the armour. Dawnguard.esm sets it
to `ARMO` `DLC1VampireLordCape` (Dawnguard.esm:015BC1). Skyrim.esm and Update.esm leave it
empty, so without Dawnguard there is no cloth.

The player's vampire change script does not put this armour on. It takes off everything, sets
the race, and equips `DLC1ClothesVampireLordArmor` (Dawnguard.esm:011A84), whose only model is
`VampireLordArmor.nif`, the dark cloth that hangs down the back.

When that armour's model is attached to an actor's third-person body, the cloth starts on
the object the string setting `sVerletCape` names. Dawnguard.esm sets it to
`vamplordcapemesh`, and the model spells the object `VampLordCapeMesh`: the name is matched
without case. If the object is a
node, the first triangle shape below it is used. In
`meshes\actors\vampirelord\character assets\vampirecape.nif` it is a `BSTriShape` with 70
vertices and 108 triangles.

## Setup

- **Pins.** The 12 vertices with the highest local z are pinned. These are the top edge at
  the shoulders. Each frame a pin is put back at its rest position times the shape's world
  transform, so the pins follow the body.
- **Edges.** Each triangle adds its three edges. An edge shared by two triangles is added
  twice. The rest length of an edge is its world length at setup.
- **Start.** Each vertex starts at its world position, and its last position is the same, so
  it starts at rest.

## Each frame

```mermaid
flowchart TD
    A[Frame] --> B{dt ≤ 0?}
    B -- yes, paused --> Z[Skip]
    B -- no --> C[Integrate every free vertex]
    C --> D[Iteration 1 of 50]
    D --> E[Every edge: move both ends half the error]
    E --> F[Push vertices out of the three capsules]
    F --> G[Put pins back on their targets]
    G --> H{50 iterations done?}
    H -- no --> E
    H -- yes --> I[Write local positions back to the shape]
```

The step `h` is fixed at 0.033 s, whatever the frame time. One step runs per drawn frame.
The integration is:

```text
x_new = x + (x - x_prev) * (h / h_prev)
x_new.z = x_new.z - 1500 * h * h
```

Gravity is 1500 units per second squared, down world z: 1.6335 units per step. There is no
damping, no wind, no force from the actor's motion, and no speed limit. With a fixed step,
`h / h_prev` is 1.

The edge rule: for an edge of rest length `L` and current length `d`, each end moves by
`(d - L) / 2` toward the other. Edges run in list order, and each move is seen by the next
edge. Example: an edge of rest length 10 stretched to 12 moves each end 1 unit inward.

## Collision

Each iteration pushes a vertex that is inside a capsule out to the capsule's surface, along
the line from the nearest point on the capsule's segment. There are three capsules.

| Capsule | Segment | Radius |
| --- | --- | --- |
| Body | Vertical, from the actor's position plus `r` to the position plus `height - r + 50` | `max(0.5 * scale * the larger of the bounds' X and Y sizes, 16)` |
| Left calf | The physics capsule of `NPC L Calf [LClf]`, end points times 69.99125 | The shape radius times 69.99125 times 2 |
| Right calf | The same on `NPC R Calf [RClf]` | The same |

69.99125 is the Havok-to-game scale: one Havok metre is about 70 game units.

The bounds are the `BBX` box of the actor's skeleton, else the `OBND` of its base record. The box is
fixed: wings and the drawn meshes do not change it. Each size is the full size, not the half.
`height` is the Z size of the same box times the scale. The scale is the actor's own scale times the
`NPC_` height and the race's height. The radius is set once, at setup.
The end points follow the actor after each animation update. A calf without a capsule shape
gets no capsule. There is no ground plane.

Worked example for the body capsule: the Vampire Lord's skeleton has a box of 44 by 28 by 145 units,
and the male race's height is 1.08. The radius is `0.5 * 1.08 * 44` = 23.76 and the height is
`1.08 * 145` = 156.6. The segment runs from 23.76 to 156.6 - 23.76 + 50 = 182.84 units above the
actor's position.

A vertex closer than 0.000001 to the segment is put on the segment. Only the current position
moves, not the last one.

## Space and write-back

The solver runs in world space. At the end of the frame it writes each vertex back in the
shape's local space. Normals are not changed.

## Lifetime

The cloth is never reset while it lives: not on load, on a teleport, or after a long move.
Every cloth steps every frame, with no distance or visibility check. It is removed when the
actor's 3D is unloaded, and a new one starts from the rest pose the next time the armour is
attached.

## Settings

The game finds the cape by name: the game setting `sVerletCape` names the node of the actor's
model that becomes cloth. Its default is "vamplordcapemesh", and `Skyrim.esm` does not change
it. The `[Verlet]` section of the INI holds the rest:

| Setting | Default | Meaning |
| --- | --- | --- |
| `uCapeClothNumPin:Verlet` | 12 | The number of pinned points |
| `fGravity:Verlet` | -1500 | Gravity along Z |
| `uiNumIter:Verlet` | 50 | Iterations, unless the cloth has its own count |
| `bUseConstantStepDelta:Verlet` | 1 | The step is always 0.033 s. With 0, the step is the frame time |
| `fVerticalCapsuleOffset:Verlet` | 50 | Added to the top of the body capsule |

The cloth takes one step per frame, and none in a frame with no time.
