---
type: Subsystem
title: Magic effect archetypes
description: How OpenSky runs each MGEF archetype: the four kinds of rule, the combat loop and world
  hooks, and the values OpenSky chose.
tags: [engine, magic, effects, combat, actors]
---

# Magic effect archetypes

This page lists what each archetype does in OpenSky. The game's rules and their sources are on [the
Skyrim page](../../skyrim/magic/archetypes.md). How a timed effect is stored, ticked, and saved is
on the [magic](active-effects.md) page.

The game settings named on the Skyrim page were read from the vanilla plugins with `openskycli gmst
list`.

## Four kinds of rule

Each archetype has one rule (`MagicArchetypeRule`). The rule decides where the archetype acts.

| Kind | Where it acts | Archetypes |
| --- | --- | --- |
| Actor values | The target's actor values, in the effect runtime | Value Modifier, Dual Value Modifier, Peak Value Modifier, Value and Parts, Absorb, Accumulate Magnitude, Invisibility |
| Influence | The combat loop, through `ActorMagicInfluence` | Calm, Frenzy, Demoralize, Rally, Turn Undead, Paralysis, Etherealize |
| Effect list | The target's running effects | Dispel, Cure Disease, Cure Poison, Cure Paralysis |
| World | The session, through `MagicWorld` | Stagger, Spawn Hazard, Cloak, Bound Weapon, Disarm, Soul Trap, Slow Time, Summon Creature, Reanimate, Banish, Command Summoned, Werewolf, Vampire Lord, Werewolf Feed, Light, Enhance Weapon, Detect Life, Telekinesis, Grab Actor, Guide, Disguise |

A timed carrier is stored, so `HasMagicEffect` sees it.

An effect that acts on no actor value still stores one value at index -1 (none) that holds its
`EFIT` magnitude. Cloak reads its radius there, and the save keeps it with no format change.

## Actor values

Value and Parts uses 1 for both `fMagicVACPartTargetedMult` and `fMagicVACNoPartTargetedMult`.

## Influence

The combat loop reads `ActorMagicInfluence` for each actor every step.

| Archetype | Combat loop |
| --- | --- |
| Calm | Leaves the fight and stands still |
| Frenzy | Fights the player and every NPC it detects, even when neutral |
| Demoralize | Flees once it perceives the one it fights |
| Turn Undead | As Demoralize |
| Rally | Never flees, not even when hurt |
| Paralysis | Leaves the fight and [falls as a ragdoll](../physics/ragdoll.md) until it ends; the player cannot move |
| Etherealize | No blow lands from it or on it |

Calm and Frenzy each hold a share of Aggression: the wanted value (-1 or 3) less the value when the
effect starts. An effect takes only its own share back when it ends. The one that started last
decides the behaviour while both run.

`breakConcealment` ends Invisibility and Etherealize on an actor that acts. These call it: a cast of
a spell without an Invisibility effect, a melee swing that finds an actor, a shot arrow or bolt, an
activation, and the start of a dialogue with the player, for the NPC.

## World

The effect runtime queues a `MagicWorldAction`, and `MagicCoordinator` carries it out after
the change, through `MagicWorld`. A queue keeps the runtime a value with no world inside it.

- Stagger: an NPC plays the combat loop's stagger; the player's graph gets `staggerMagnitude` and
  then `staggerStart`.
- Cloak: OpenSky casts the associated spell once a second on every hostile living actor inside the
  radius. The rate is an OpenSky choice; the wiki names none.
- Slow Time: the world never runs below 1% (an OpenSky floor, so a magnitude of 0 cannot stop every
  clock). The session runs the world sim, animation, and particles at the world share, and the
  camera at the player's share. The player's effects tick on the player's clock while time is slow,
  so an 8 second Slow Time ends after 8 seconds of the player's time.
- Summon Creature: a target-location summon is a spawned actor in the caster's cell; the next cell
  build draws it. OpenSky takes the navmesh point nearest the aim point that lies within the reach,
  has a sphere of radius `s` free above it, and that the caster can path to. Where no resident
  navmesh gives such a point, it sweeps a sphere of radius `s` from the caster toward the aim point
  and stands the summon where the sphere first meets a wall.
- Summon fade: over `fSummonedCreatureFadeOutSeconds` the renderer drops a growing share of the
  summon's pixels in a fixed screen pattern, so it is gone when the time ends. The magic readout
  shows each fading summon's share.
- Light: the renderer draws it as one more point light.
- Held effects: a hold no landing renews ends after 1.5 seconds, an OpenSky number.
- Telekinesis: the body floats 150 units in front of the caster, never nearer than
  `fMagicTelekinesisDistanceMin` (64). When the hold ends, the body is thrown along the aim at 1,200
  units a second. [WARNING] The hold distance and throw speed are OpenSky numbers.
- Grab Actor: a grabbed player is knocked back at 15 times 100 units a second. [WARNING] The
  player's scale is OpenSky's.

## Cloak knock

When a cloak's spell lands, OpenSky pushes each target away from the cloak's holder at
`impactForce * fProjectileKnockMultBiped` (0.25), read as a Havok speed and scaled to units: about
875 units a second for Shield Charge. The push knocks the actor down as a ragdoll, the path
`PushActorAway` uses ([knockdown](../../skyrim/physics/ragdoll.md#knockdown)).

[WARNING] The speed scale is OpenSky's reading; no source gives it.
