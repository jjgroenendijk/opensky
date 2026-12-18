---
type: Subsystem
title: Trigger volumes
description: Invisible volumes from NIF trigger bodies and XPRM primitives, the capsule
  test, enter and leave events once per frame, and leave events on cell unload.
tags: [engine, world, collision, triggers, papyrus, streaming]
---

# Trigger volumes

A trigger volume is an invisible shape. When an actor walks in or out, a script gets
`OnTriggerEnter` or `OnTriggerLeave`. Each cell has a trigger set beside its
[static collision](collision-world.md). The Papyrus side is on the
[Papyrus activation](papyrus-activation.md#ontriggerenter-ontriggerleave-and-ontrigger) page.

## Two sources

| Source | What it is | Placement |
| --- | --- | --- |
| A NIF body on SkyrimLayer 12 | A `bhkRigidBody` in the reference's mesh whose Havok filter names the trigger layer | Reference, then body, then shape, like a solid shape |
| An `XPRM` primitive | A `REFR` field: an invisible volume with no mesh ([world records](../formats/world-records.md)) | The reference matrix: `DATA` position and rotation. The game ignores `XSCL` here |

A body is a trigger only if it names layer 12 (`SKYL_TRIGGER`). That is not the same as "not
solid". Layer 15 (`SKYL_NONCOLLIDABLE`), the `No Collision` flag, and a non-simple response type
are all not solid, but they are not triggers. The count of filtered bodies still counts every
body that is not solid, triggers included.

The mesh pass runs after the solid build, over the same placements, and reads models from the
same cache. Nothing decodes twice. Exterior and interior builds both return the solid set and
the trigger set together, so neither path can forget one. Interiors matter: dungeons have many
triggers.

Each volume names its reference by `ReferenceKey`, because a script instance is addressed that
way. A reference with no runtime key could never reach a script. It is skipped and counted, not
placed under a guessed identity.

## Which primitives become volumes

Only `box` and `sphere`. The others are counted as excluded:

- `portalBox` is room portal geometry for occlusion, not gameplay.
- A `box` on a room marker (a reference with `XRMR`) is room bounds for occlusion too
  ([rooms and portals](../formats/placed-references.md#rooms-and-portals)).
- `line` is not a volume.
- `none` has no shape.

Making any of these a trigger would fire events for scripts that never asked. Vanilla
`Skyrim.esm` has 3135 portal boxes and 233 lines, so most non-box primitives are excluded, and
the count makes that visible.

### The collision layer

A primitive's `XTRI` names its Havok collision layer by the `COLL` record's index (`BNAM`).
The layer decides what the box or sphere is:

| Layer | Result | Vanilla examples |
| --- | --- | --- |
| No `XTRI` | Trigger | Most primitives |
| `COLL` flag 0x01 (trigger volume) set | Trigger | 12 `L_TRIGGER`, 22 `L_ACTORZONE`, 54 `L_TRAP_TRIGGER` |
| The `L_CHARCONTROLLER` layer collides with it | Solid collision that blocks actors | 1 `L_STATIC`, 2 `L_ANIMSTATIC`, 31 `L_STAIRHELPER`, 35 `L_COLLISIONBOX` |
| Anything else | Neither | 15 `L_NONCOLLIDABLE`, 49 `L_NAVCUT` |

Which layers collide is the `CNAM` list of each `COLL`. In `Skyrim.esm`, 1,374 boxes carry
`XTRI`. The largest groups are 439 on layer 49, 217 on layer 2, 159 on layer 22, 127 on
layer 31, and 114 on layer 0. Without `XTRI` the game puts the volume on layer 22
(`L_ACTORZONE`); OpenSky keeps these as triggers. A box on layer 23 (`L_PROJECTILEZONE`)
always takes the exact test, even with no rotation ([the game's test](#the-games-test)).

A sphere's radius is `halfExtents.x`. Neither UESP's `REFR` page nor xEdit's
`wbStruct(XPRM, ...)` says which axis holds it. The data answers: all 137 sphere primitives in
`Skyrim.esm` store the same value on all three axes, so any axis works.

The half-extents are before scale, in the reference's own frame. The placement matrix carries
both pose and size. It is built by the same call as for meshes, so the engine has one `REFR`
rotation convention ([coordinates](../decisions/coordinates.md)). Like the game, OpenSky builds an
`XPRM` volume at scale 1 and ignores `XSCL`, so the half extents are used as they are
([the game's test](#the-games-test)). A mesh trigger scales with its reference.

## The body test

Each actor is tested by its own body. A human is one upright capsule. A long body, such as a
horse, is the body capsule along its long axis and the two end capsules that reach the ground
([character shapes](character-shapes.md#long-bodies)). The broad phase uses the body's world box,
grown by 14 units, and the same kind of tree as the solid set. A box with no rotation, outside
layer 23, then only compares its world box with that grown box, as the game does. Every other
volume takes a test per shape and per capsule, which answers yes or no. It needs no contact
normal or depth, so it is simpler than the solid capsule collider:

| Shape | Test | Exact? |
| --- | --- | --- |
| `box` | The capsule segment moves into box space. The closest point pair is found by projecting back and forth, and both points go back to world space before measuring | Exact for rotation, translation, and uniform scale, which a `REFR` matrix has. Approximate for uneven scale |
| `sphere` | Segment to center distance against capsule radius plus scaled sphere radius | Exact |
| `capsule` | Segment to segment distance against the two radii | Exact |
| Convex, triangle mesh | World box overlap only | Too generous: a capsule in an empty corner of the box still counts as inside |

The mesh shortcut is on purpose. Creation Kit triggers are nearly always primitives. For a script
event, firing a little early is safer than missing it. The test uses a tolerance of 0.02 units,
like the solid collider, so a capsule that touches a surface also counts as inside a trigger at
the same place.

## Enter and leave

The test runs once per rendered frame, not in the 120 Hz movement steps, for the player and
every loaded actor that is alive. A trigger is a gameplay event. A player standing still would
otherwise queue 120 script events a second. The cost: a volume can be entered up to one frame
late. The test runs for both interiors and exteriors. An interior replaces the exterior world,
so it answers alone.

Each loaded volume keeps the list of actors inside it and one first in, first out queue of
events, as in the game. Each frame, for each volume:

- an actor inside that is not on the list enters, whether it walks, stands, or rides;
- an actor on the list that is no longer inside leaves;
- an actor that crossed the volume during the frame without ending inside enters and leaves.

The new events of a volume join its queue in that order, each group sorted by `ReferenceKey`.
Then each volume sends the event at the front of its queue, at most one per frame. Nothing is
cancelled: an actor that walks in and out before its enter is sent gets both, on two later
frames. A mount and its rider each enter by their own body. Of the events that several volumes
send on one frame, OpenSky sends the enters before the leaves. So a script that hands over from
one volume to the next sees the new volume first. This order is OpenSky's choice.

For example, a horse and its rider stop in a box on the same frame. The box sends the horse's
enter on that frame and the rider's on the next.

A volume a script disables leaves the loaded set when its cell is rebuilt. It forgets its list
and its queue and sends nothing. When it comes back, every actor standing in it enters again.

The crossing test uses sample poses about one capsule radius apart, at most 16, without the two
end points. A normal walking frame moves much less than a radius, so it has no samples. A jump
longer than 16 radii samples more coarsely, so a very thin volume can still be missed. An exact
swept test was not worth the extra code for an event a script can also poll.

The fly camera has no body. Leaving walk mode freezes the player on the lists it is on.
Switching to fly inside a volume is not a leave the player made. The leave fires on the first
walk-mode frame that finds the capsule outside.

Only the player's move is swept. An NPC is tested where it is drawn at each frame, with no
samples between frames. The opening's Alduin sets a quest stage this way when he flies through a
trigger on his way to Helgen.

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
does Tullius ([opening cart ride](opening-cart-ride.md#the-gate-triggers)).

The stage 20 box's script casts `akActionRef` to `Actor` and compares its base with
`MQ101Horse`. The horse carries scripts that extend `ObjectReference`, but the cast follows the
form, so it still gives the horse as an `Actor`.

## Cell unload

An actor cannot stay inside a volume whose cell is gone. So an unload first sends every queued
event of the cell's volumes, then a leave for each actor on their lists. It is never a silent
drop. All unload paths pass through one
place: grid eviction, a coverage change, and a door replacing the scene. The leave fires even
if the cell's identity did not resolve, because the volume has a `ReferenceKey` either way.

The order matters. Detaching a cell from Papyrus retires its script instances and removes their
queued events. A leave queued after that would be thrown away. So the leave fires first. The
limit: a non-persistent instance is retired in the same frame, so its `OnTriggerLeave` is removed
by that purge. A persistent reference's instance survives and receives it.

## Lifetime

The trigger set is built on the build queue, in the same call as the render scene and the solid
set. It is immutable, travels to the main thread as a plain value, and is released with its cell.
Queries over several cells visit them in `(x, y)` order, not dictionary order, because the result
orders script events.
