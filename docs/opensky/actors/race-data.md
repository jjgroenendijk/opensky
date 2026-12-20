---
type: Subsystem
title: Race data in OpenSky
description: What OpenSky does with the RACE DATA values and flags, such as flight radius, biped objects,
  and the flag bits.
tags: [format, plugin, actors, race]
---

# Race data in OpenSky

The game's use of each `RACE` `DATA` value is on [the Skyrim page](../../skyrim/formats/race-data.md).

## What OpenSky does with them

- Flight radius: a flying actor's path curve starts with a lead point two radii ahead, and its
  goal stays one radius above the ground ([dragon flight](../../skyrim/world/dragon-flight.md#the-flight-path)).
- Shield and body biped objects: the armour skill roll leaves out the armour in the race's
  shield slot and counts the armour in its body slot twice. A race with -1 has no such slot.
- Head and hair biped objects: the race menu takes off the armour over either slot, and
  everything held in a hand, while it is open, and puts them back on when it closes. A cut
  head is not built while armour covers the head slot, and loses its hair while armour covers
  the hair slot.
- Flags 2 `0x2`: a fleeing actor of such a race with Aggression 0 and Confidence 0 turns on the
  player at the player's first hit, with no friendly-fire allowance.
- Flags 2 `0x1`: a walker of such a race, or of no race, steers round moving actors by velocity
  obstacles while the `bUseVelocityObstacles` switch is on
  ([velocity obstacles](../ai/velocity-obstacles.md)).
- Flags 2 `0x8`: a ridden mount of such a race, or with `ActorTypeHorse`, is driven by its
  rider. Any other ridden mount, such as a dragon, keeps its own flight.
- Flags 2 `0x10`: a ridden mount starts combat only with this bit, never with `ActorTypeHorse`,
  and never while the player gets off. The ridden dragon's attack order and its own choice of
  the next enemy pass this check ([aggro radius](../ai/aggro-radius.md)).
- `0x1000000`: a walker of such a race keeps its push contacts at the proxy tolerance of 0.05
  Havok units, not 0.1 ([character contacts](../physics/character-contacts.md)).
  `openskycli game state actors` shows `controller` as `proxy` or `rigidBody`.
- `0x80000000`: the actor's path requests avoid roads, with the two cost factors above
  ([navigation](../ai/navigation.md#search)).
- `0x8000`: a walking actor with no look target looks along its path
  ([head tracking](../../skyrim/animation/head-tracking.md#the-path-point)).
- `0x40000`: `openskycli game state furniture <ref>` reports layer 33 for a standing actor of
  such a race ([furniture](../world/furniture.md#sitting-down-and-standing-up)).
