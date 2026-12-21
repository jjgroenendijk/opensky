---
type: Subsystem
title: Impulses, knockback, and splashes
description: How OpenSky runs the game's push, physics damage, and splash rules, and its collision sounds.
tags: [engine, combat, physics, water]
---

# Impulses, knockback, and splashes

The game's rules are on [the Skyrim page](../../skyrim/physics/impulses.md). The setting values are
read with `openskycli gmst list fKnock`.

## Physics damage

OpenSky runs both of the game's rules from the contacts its body solver reports. In each physics
step the solver notes, for each body, the static references and the other bodies it touched, and the
fastest the two met along the contact normal. A body that touches nothing does no damage work. One
contact hurts once, until the two stop touching.

- Against an object that is not an actor, the struck reference takes the second rule with the
  body's mass. The body itself takes it too, with 10,000 for a static shape on the other side. A
  reference that is not destructible takes nothing. The rule reads its speed in physics units, so
  the solver's speed is divided by `PhysicsStep.havokToGameUnits` first.
- An actor's capsule is not in the body solver, so the contact with an actor is the overlap of
  the body's bounding sphere and the actor's capsule. A body on a biped collision layer belongs
  to an actor, so it hurts no actor.
- The speed against an actor is in game units per second, less the actor's own speed along the same
  way. `ImpulseRuntime` takes the actor's speed from how far its feet moved since the last step.
- A body the player throws with telekinesis is marked with `markThrownByPlayer`. It does not hurt the
  player until its first new contact, its first collision sound, or its first damaged actor.

A loose body that loses at least `BodyCollisionTracker.minimumSpeedLoss` (150) units per second
between two steps has hit something, and makes a sound. The body's material (`MATT` of its first
collision shape) names the impact data set in `HNAM`, through its parents if it names none
([MATT](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/MATT)). The surface the body
touched last picks the set's entry, as it does for a weapon blow. That surface is the `MATT` of
the static shape or the other body. A shape that names none, such as the land, takes the
material of the land texture under the contact point. The impact plays its sound and its model
at the body. A harder hit is louder: the level grows from 0.25 at the
threshold to full at a loss of 800. After a hit the body stays silent for 15 steps, so a bounce
or a slide does not rattle.

[WARNING] The threshold, the levels, and the quiet steps are OpenSky's values, in the
[unverified values](../unverified-values.md).

## Checking it in the game

`openskycli game state impulses` shows the settings in use and the newest knocks, pushes,
splashes (`weight`, `sound`, `scale`), physics hits, and collisions (`speedLoss`, `gain`,
`material`). `openskycli game debug knock <ref> <damage>` knocks an actor back as a melee
hit from the player would.
