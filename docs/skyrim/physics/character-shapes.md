---
type: Game Behaviour
title: Character shapes
description: The collision shape the game builds for a character from its skeleton's bound.
tags: [engine, physics, actors, collision]
---

# Character shapes

The game builds a character's collision shape from the `BBX` bound of its skeleton model, a
`BSBound` extra data block on the root ([NIF extra data](../formats/nif-extra-data.md)). The bound
is a centre and a half size on each axis. Only some actors [scale it](#size-and-scale). The bounds
below were read from the install.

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
([character contacts](character-contacts.md)). While an actor sits, its hit bodies are on that layer
whatever its race ([sitting](../world/furniture.md#sitting-down-and-standing-up)).

## Size and scale

The keyword `ActorTypeNPC`, on the actor's base or on its current race, decides what the [full
scale](../actors/actor-resolution.md#height) changes. A child race is one with the child flag. The
player and NPCs use the same rules.

| Actor | Shape width | Shape height | Step height |
| --- | --- | --- | --- |
| Has `ActorTypeNPC`, not a child race | Not scaled | Not scaled | 31 |
| Has `ActorTypeNPC`, child race | Not scaled | × full scale | 31 |
| Does not have `ActorTypeNPC` | × full scale | × full scale | 31 × full scale |

The full scale includes the reference scale, so an adult human with reference scale 2 still has the
normal capsule. The [step rule](ground-and-water-contact.md#steps) uses the step height.

All playable races and their vampire versions have the keyword. So a player of any playable race has
radius 18, height 128, and step height 31. The Vampire Lord and the werewolf do not have it.

Example: a male Vampire Lord has full scale 1.08. His capsule has radius 18 × 1.08 = 19.4 and height
145 × 1.08 = 156.6, and his step height is 33.5.

## Upright bodies

When the height half size, hz, is at least both horizontal half sizes, the shape is an upright
capsule. Its radius is r = (hx + hy) / 2, and its segment runs ±(hz − r) about the centre. A
human gets r = 18 and a height of 128. The player uses the human skeleton, so the same capsule.
The bottom of the capsule of an NPC other than a dragon is at its feet point.
The game also builds an eight-sided prism with a pointed bottom of the same size, but it always
selects the capsule. Only a debug console command switches to the prism.

A skeleton with no bound gets the game's half size of 25 on every axis, so an upright capsule of
radius 25 and height 50.

## Long bodies

When a horizontal half size is larger than hz, the long axis is the larger of x and y. The radius
is r = min(other horizontal half size, hz). When r is less than 0.75 × max(other, hz), as for the
horse, the game builds three capsules:

- A body capsule along the long axis, of radius r, raised to z = (max − r) + max.
- Two upright end capsules of radius max − r, about 8 units inside the ends of the body segment.
  Each has a segment of only 2 units, so it is almost a sphere. Both ends are alike, and they
  reach the ground.

A horse gets a body capsule of radius 31.82, from 71.47 units behind its centre to 71.47 in front,
at a height of 137.22 above its feet. So it spans heights 105.4 to 169.0. Its end capsules have
radius 52.7 and stand 63.47 units in front of and behind its centre, with a segment from 51.7 to
53.7 units up. So both reach from 1 unit below the feet to 106.4 units up.

A long body has no upright capsule. The three capsules are the whole shape, with a rider and
without. The [rider keeps an upright body](../world/riding.md#rider-state), which touches only
triggers.

- The end spheres are what touches the ground, slopes, and steps. Below a height of 105, only
  they touch anything. A horse's legs have no collision.
- The step rule for a long body probes from the tip of the end nearer the contact
  ([steps](ground-and-water-contact.md#steps)).
- All three capsules turn with the actor's heading.
- A race with Tilt Front/Back pitches the whole shape with the ground, by at most 47 degrees,
  and Tilt Left/Right also rolls it ([walkable
  slopes](ground-and-water-contact.md#walkable-slopes)). The lean comes from four probes, 71.47
  units ahead, behind, left, and right of a horse's centre: the half length of the body segment.
  Each probe's height comes from a step or stair contact near it, or else from a ray that starts 31
  units above the probe and looks 175 units down ([actor
  tilt](../actors/actor-tilt.md#the-ground-height-for-a-long-body)).
- In one update the game first turns the shape with the new heading and the tilt it stored in the
  last update. Then the body moves, and then the game works out the next tilt. So a change of the
  ground reaches the shape one update later.
- In a race without the tilt flags the stored tilt fades to 0, and the three capsules stay level.
- A moving long body that pushes another character turns that character away for a short time
  ([touching other characters](character-contacts.md)).

An upright body's capsule does not turn or tilt, except during a paired animation that tilts
the body ([actor tilt](../actors/actor-tilt.md#when-the-tilt-is-reset)).
