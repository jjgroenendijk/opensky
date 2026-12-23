---
type: Subsystem
title: Trigger volumes
description: How OpenSky builds trigger volumes from NIF phantoms and XPRM primitives, tests actors with their own bodies, sends enter and leave events once per frame, and sends leave events on cell unload.
tags: [engine, world, collision, triggers, papyrus, streaming]
---

# Trigger volumes

The game's rules are on [the Skyrim page](../../skyrim/physics/trigger-volumes.md). Each cell has a
trigger set beside its [static collision](collision-world.md).

## Two sources

The count of filtered bodies counts every body that is not solid, phantoms included. When no
`COLL` record is loaded, a phantom is a trigger only on layer 12.

The mesh pass runs after the solid build, over the same placements, and reads models from the
same cache. Nothing decodes twice. Exterior and interior builds both return the solid set and
the trigger set together, so neither path can forget one. Interiors matter: dungeons have many
triggers.

Each volume names its reference by `ReferenceKey`, because a script instance is addressed that
way. A reference with no runtime key could never reach a script. It is skipped and counted, not
placed under a guessed identity.

## Which primitives become volumes

OpenSky counts the primitives that are not volumes as excluded. Making any of these a trigger would
fire events for scripts that never asked, and the count makes that visible.

## The collision layer

OpenSky keeps primitives with no `XTRI` as triggers.

The placement matrix is built by the same call as for meshes, so the engine has one `REFR` rotation
convention ([coordinates](../decisions/coordinates.md)).

## The body test

Each actor is tested by its own body. A human is one upright capsule. A long body, such as a
horse, is the body capsule along its long axis and the two end capsules that reach the ground
([character shapes](character-shapes.md#long-bodies)). The broad phase uses the body's world box,
grown by 14 units and stretched by the planned move, and the same kind of tree as the solid set.
The planned move is the velocity that the walk controller wanted in its last step, before an edge or
a wall held it, over 1/60 s. A box with no rotation, outside
layer 23, then only compares its world box with that grown box, as the game does. Every other
volume takes a test per shape and per capsule, which answers yes or no. It needs no contact
normal or depth, so it is simpler than the solid capsule collider:

| Shape | Test | Exact? |
| --- | --- | --- |
| `box` | The capsule segment moves into box space. The closest point pair is found by projecting back and forth, and both points go back to world space before measuring | Exact for rotation, translation, and uniform scale, which a `REFR` matrix has. Approximate for uneven scale |
| `sphere` | Segment to center distance against capsule radius plus scaled sphere radius | Exact |
| `capsule` | Segment to segment distance against the two radii | Exact |
| Hull | Segment to triangle distance for each face, or the segment starts inside every face | Exact |
| Triangle mesh | Segment to triangle distance for each triangle | Exact. The inside of a closed mesh is not inside |

The test uses a tolerance of 0.02 units, like the solid collider, so a capsule that touches a
surface also counts as inside a trigger at the same place. A primitive adds the game's margin of
about 7 units. Acoustic spaces use the same test without this margin.

## Enter and leave

The test runs once per rendered frame, not in the 120 Hz movement steps, for the player and
every loaded actor that is alive. A trigger is a gameplay event. A player standing still would
otherwise queue 120 script events a second. The cost: a volume can be entered up to one frame
late. The test runs for both interiors and exteriors. An interior replaces the exterior world,
so it answers alone.

Each loaded volume keeps the list of actors inside it and one first in, first out queue of
events, as in the game. Each frame, for each volume:

- an actor inside that is not on the list enters, whether it walks, stands, or rides;
- an actor on the list that is no longer inside leaves.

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

Only the place of the body at the end of the frame counts. A body that crosses a volume within one
frame sends nothing, as in the game.

The fly camera has no body. Leaving walk mode freezes the player on the lists it is on.
Switching to fly inside a volume is not a leave the player made. The leave fires on the first
walk-mode frame that finds the capsule outside.

An NPC is tested where it is drawn at each frame. The opening's Alduin sets a quest stage this way
when he flies through a trigger on his way to Helgen.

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
