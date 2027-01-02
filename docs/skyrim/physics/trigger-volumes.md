---
type: Game Behaviour
title: Trigger volumes
description: What makes a trigger volume - NIF trigger bodies and XPRM primitives, the collision layer, and the game's own test, events, and queue.
tags: [engine, world, collision, triggers, papyrus, streaming]
---

# Trigger volumes

A trigger volume is an invisible shape. When an actor walks in or out, a script gets
`OnTriggerEnter` or `OnTriggerLeave`. The Papyrus side is on the
Papyrus activation page.

## Two sources

| Source | What it is | Placement |
| --- | --- | --- |
| A NIF body on SkyrimLayer 12 | A `bhkRigidBody` in the reference's mesh whose Havok filter names the trigger layer | Reference, then body, then shape, like a solid shape |
| An `XPRM` primitive | A `REFR` field: an invisible volume with no mesh ([world records](../formats/world-records.md)) | The reference matrix: `DATA` position and rotation. The game ignores `XSCL` here |

A body is a trigger only if it names layer 12 (`SKYL_TRIGGER`). That is not the same as "not
solid". Layer 15 (`SKYL_NONCOLLIDABLE`), the `No Collision` flag, and a non-simple response type
are all not solid, but they are not triggers.

## Which primitives become volumes

Only `box` and `sphere` are volumes. The others are not:

- `portalBox` is room portal geometry for occlusion, not gameplay.
- A `box` on a `RoomMarker` reference is room bounds for occlusion too ([rooms and
  portals](../formats/placed-references.md#rooms-and-portals)).
- `line` is not a volume.
- `none` has no shape.

Vanilla `Skyrim.esm` has 3135 portal boxes and 233 lines, so most non-box primitives are not
volumes.

### The collision layer

A primitive's `XTRI` names its Havok collision layer by the `COLL` record's index (`BNAM`).
The layer decides what the box or sphere is:

| Layer | Result | Vanilla examples |
| --- | --- | --- |
| No `XTRI` | Trigger | Most primitives |
| `COLL` flag 0x01 (trigger volume) set | Trigger | 12 `L_TRIGGER`, 22 `L_ACTORZONE`, 54 `L_TRAP_TRIGGER` |
| The character controller layer (30) collides with it | Solid collision that blocks actors | 1 `L_STATIC`, 2 `L_ANIMSTATIC`, 31 `L_STAIRHELPER`, 35 `L_COLLISIONBOX` |
| Anything else | Neither | 0 `L_UNIDENTIFIED`, 15 `L_NONCOLLIDABLE`, 49 `L_NAVCUT` |

A box on layer 15 can still be picked with the activate key
([clickable volumes](../world/activation-pick.md#clickable-volumes)).

Which layers collide comes from a table built into the game, not from the `CNAM` list of each
`COLL`. The two differ for layer 0: its `COLL` says that it collides with characters, and the game's
table says no. In `Skyrim.esm`, 1,374 boxes carry
`XTRI`. The largest groups are 439 on layer 49, 217 on layer 2, 159 on layer 22, 127 on
layer 31, and 114 on layer 0. Without `XTRI` the game puts the volume on layer 22
(`L_ACTORZONE`). A box on layer 23 (`L_PROJECTILEZONE`)
always takes the exact test, even with no rotation ([the game's test](#the-games-test)).

A sphere's radius is `halfExtents.x`. Neither UESP's `REFR` page nor xEdit's
`wbStruct(XPRM, ...)` says which axis holds it. The data answers: all 137 sphere primitives in
`Skyrim.esm` store the same value on all three axes, so any axis works.

The half-extents are before scale, in the reference's own frame. The placement matrix carries
both pose and size. The game builds an
`XPRM` volume at scale 1 and ignores `XSCL`, so the half extents are used as they are
([the game's test](#the-games-test)). A mesh trigger scales with its reference.

## The game's test

The game tests each actor by its own character body, not by a capsule rule. A volume on layer 22
touches only character bodies among the actor layers, so an actor's ragdoll counts only when the
actor is dead or ragdolled. For a horse the body is its long body: a capsule of radius 31.8 that
runs 71.5 units to each side of the middle at height 137, and an end capsule of radius 52.7 at
each end ([character shapes](character-shapes.md#long-bodies)).

| Volume | Test |
| --- | --- |
| A box with any rotation, or a sphere | The exact shape test of the body against the oriented box or the sphere, with a margin of about 0.1 Havok units (about 7 units) |
| A box with no rotation at all | Only an overlap of the two axis-aligned bounding boxes |
| A convex shape in a mesh | The bounding boxes first, then the exact test of the body against the shape |
| A triangle mesh | The bounding boxes first, then the body against each triangle, so the mesh is a surface |

"No rotation" means the reference's own three `DATA` angles are all exactly 0 (or -0); the
parent's rotation plays no part. Even a tiny angle gives the exact test. A sphere never uses the
box test, and neither does a box on layer 23 (`L_PROJECTILEZONE`). On the box path the volume's box
is the reference position plus and minus the half extents, and the actor's box is the world box of
its character body at its current place, not its animated pose. That box is grown on every side by
about 0.2 Havok units (about 14 units) and stretched along the move the controller plans for the
physics step.

Zero sizes:

- On the box path, a box with any half extent within about 1e-7 of 0 makes no volume. A negative
  half extent counts by its size.
- On the exact path, a box with any half extent of 0 or less, or a sphere with a radius of 0 or
  less, becomes a sphere of radius 1 unit.

Building a primitive volume sets the reference's scale to 1.0, so `GetScale` on it answers 1.0.
A trigger in a mesh is different: it scales with its reference, because the model's shapes are
cloned at the reference's scale, and each frame the trigger takes its place and rotation from its
node. Only the phantom kind of mesh body sends events. A rigid body on the trigger layer sends no
enter, leave, or `OnTrigger`.

Who gets the events:

- Every actor, not only the player, by the same rule. There is no process-level or cell rule:
  any body in the physics world that overlaps the volume and passes the collision filter is
  checked. An actor whose 3D is not loaded has no body, so it is never seen. Other layers that
  collide with the volume can enter too.
- A mount and its rider both. While an actor rides or sits, its own body stays in the world, but
  it touches only trigger volumes. So a ridden horse sends `OnTriggerEnter` with the horse as
  `akActionRef`, and its rider sends a second one with the rider. Which of them drives the walk
  does not matter.
- An actor that is already inside when the volume is first checked gets an enter. So does an
  actor that stops inside. Each volume keeps a list of its occupants, and any body that overlaps
  the volume and is not on the list enters, whatever its speed. An occupant that is no longer
  found leaves.

When it runs:

- Once per world physics update, after all the physics steps of the frame. It does not run while
  the game is paused or time is stopped.
- Only the place of the body at that moment counts. Nothing sweeps along the way it took, so a body
  that crosses a thin turned box, a sphere, or a mesh in one frame sends no enter and no leave. The
  exception is a box with no rotation, because the actor's box is stretched along its planned move.
- Each volume keeps one first in, first out queue for its enters and leaves together, and sends
  the event at its front once per frame. A cell unload is the exception: it sends all of them at
  once. Nothing cancels: an actor that enters and leaves before its enter is sent gets both, in
  order, on two later frames. An event names the actor by form ID, and the game looks it up again
  when it sends the event, so an actor that is gone or deleted by then gets nothing.
- `OnTrigger` is not queued. It goes out at once from the overlap pass, at most every 500 ms per
  occupant.
- A disabled or deleted volume, or one with no 3D, is not checked, and it sends no leave events.
  It keeps its list while it is skipped. When its 3D leaves the physics world, the volume's list
  and queue are dropped with nothing sent. A volume that comes back starts with an empty list, so
  every actor already standing in it gets a new `OnTriggerEnter` on the next update.

For example, an actor stands in a box when a script disables the box. The box sends no leave.
When the script enables it again, the actor gets a second `OnTriggerEnter`.

For example, the opening's stage 20 box `00084058` is an oriented box on layer 22. General
Tullius's horse rides into it and stops at `000F7B4C`, about 70 units from the box's middle
across its 96-unit half width. The horse's body overlaps the box, so the horse enters, and so
does Tullius ([opening cart ride](../world/opening-cart-ride.md#the-gate-triggers)).

The stage 20 box's script casts `akActionRef` to `Actor` and compares its base with
`MQ101Horse`. The horse carries scripts that extend `ObjectReference`, but the cast follows the
form, so it still gives the horse as an `Actor`.
