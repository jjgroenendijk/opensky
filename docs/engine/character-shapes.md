---
type: Subsystem
title: Character shapes
description: The collision shape the game builds for a character from its skeleton's bound, and
  how OpenSky gives a long body, such as a horse, its front and back.
tags: [engine, physics, actors, collision]
---

# Character shapes

The game builds a character's collision shape from the `BBX` bound of its skeleton model, a
`BSBound` extra data block on the root ([NIF extra data](../formats/nif-extra-data.md)). The bound
is a centre and a half size on each axis, times the actor's scale. The bounds below were read
from the install.

| Skeleton | Centre | Half size |
| --- | --- | --- |
| Human | (0, 0, 64) | (22, 14, 64) |
| Vampire lord | (0, 0, 72.5) | (22, 14, 72.5) |
| Horse | (0, 0, 84.52) | (31.82, 103.29, 84.52) |

Without a bound, the game uses a half size of 25 on every axis. A model flagged to use the
default gets (23, 17.5, 64).

The controller shape is not the only collision a character has. When the controller of a living
actor is built, the collision bodies of its skeleton, its hit bodies, are made animation-driven
(keyframed): they follow the animated bones. A dead actor's bodies are made dynamic, which is its
ragdoll. Race `DATA` flag `0x40000` puts the hit bodies on the solid layer `L_BIPED_NO_CC`, which
other characters' controllers collide with
([character contacts](character-contacts.md)).

## Upright bodies

When the height half size, hz, is at least both horizontal half sizes, the shape is an upright
capsule. Its radius is r = (hx + hy) / 2, and its segment runs ±(hz − r) about the centre. A
human gets r = 18 and a height of 128. The player uses the human skeleton, so the same capsule.
The game also builds an eight-sided prism with a pointed bottom of the same size, but it always
selects the capsule. Only a debug console command switches to the prism.

An NPC walks with this capsule once its skeleton's bound has loaded. Before that, and for the
player, OpenSky uses the human capsule of radius 18 and height 128. A skeleton with no bound
gets the game's half size of 25 on every axis, so an upright capsule of radius 25 and height 50.

The bound is scaled by the reference scale times the actor's height
([actor resolution](actor-resolution.md#height)).

## Long bodies

When a horizontal half size is larger than hz, the long axis is the larger of x and y. The radius
is r = min(other horizontal half size, hz). When r is less than 0.75 × max(other, hz), as for the
horse, the game builds three capsules:

- A body capsule along the long axis, of radius r, raised to z = (max − r) + max.
- Two short end capsules of radius max − r, about 8 units inside the ends of the body segment.
  They reach the ground.

A horse gets a body capsule of radius 31.82, from 71.47 units behind its centre to 71.47 in front,
at a height of 137.22 above its feet. So it spans heights 105.4 to 169.0. Its end capsules have
radius 52.7 and are centred 63.47 units in front of and behind its centre, 51.7 to 53.7 units up.
They reach about 1 unit below the feet.

A long body has no upright capsule. The three capsules are the whole shape:

- The end spheres are what touches the ground, slopes, and steps. Below a height of 105, only
  they touch anything. A horse's legs have no collision.
- The step rule for a long body probes from the tip of the end nearer the contact
  ([steps](ground-and-water-contact.md#steps)).
- All three capsules turn with the actor's heading.
- A race with Tilt Front/Back pitches the whole shape with the ground, by at most 47 degrees,
  and Tilt Left/Right also rolls it ([walkable slopes](ground-and-water-contact.md#walkable-slopes)).
  The lean comes from four probes at the end-sphere centres, 63.47 units ahead, behind, left,
  and right of a horse's centre. Each probe's height comes from a step or stair contact near
  it, or else from a ray that starts 31 units above the probe and looks 175 units down
  ([actor tilt](actor-tilt.md#the-ground-height-for-a-long-body)).
- An end that touches another character turns the long body away from it for a short time
  ([touching other characters](character-contacts.md)).

An upright body's capsule does not turn or tilt, except during a paired animation that tilts
the body ([actor tilt](actor-tilt.md#when-the-tilt-is-reset)).

In OpenSky a long body walks with three parts:

- A thin pivot capsule under the centre walks the ground. Its radius is the human 18 units, and it
  reaches up to the underside of the body capsule, 105.4 units for a horse. Its step height is
  the long body's step probe height, body radius + 31 × scale, 62.8 units for a horse.
- Each end sphere rides that same probe height above the ground under it, so an edge below the
  probe does not stop it, and a higher one does.
- The body capsule is a row of balls of its radius, no more than one radius apart.

Each step, the ends and the body balls slide with the planned move, and the largest push back
changes the move. Each part first rests where the collision pushes it out, and the move starts
there.

- [WARNING] The pivot capsule is OpenSky's own. The game has no shape under the centre: its end
  spheres carry the body, and the body pitches with the ground.
- [WARNING] OpenSky rides an end over every edge below the probe height. The game also lets a
  `MATT` stair material make a higher edge a step, and never makes a step of a body that is not a
  rigid body.

So an escort horse stops with its nose at the prisoner cart instead of walking its head through
it, and a low beam its legs pass under stops its back. The cart's bodies are on the props layer,
and the game's character layer collides with the props layer, so the cart blocks a horse that
does not tow it ([vehicles](vehicles.md)).

`openskycli game state packages <ref>` shows the shape under `movement`: `capsuleRadius` and
`capsuleHeight` for an upright body, and `endRadius`, `endOffset`, `bodyRadius`, `bodyHeight`,
and `bodyHalfLength` for a long one.

The bound loads off the main actor; a mover that starts before it is ready walks with the upright
capsule alone until its next move.
