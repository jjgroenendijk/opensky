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
- Slow Time: the coordinator keeps one value, as [the game does](../../skyrim/magic/world-effects.md#slow-time).
  It is not saved, so after a load the last running effect sets it. The session runs the world sim,
  animation, and particles at the world share, and the camera and the player's effects at the
  player's share.
- Summon Creature: a target-location summon is a spawned actor in the caster's cell; the next cell
  build draws it. OpenSky takes the navmesh point nearest the aim point that lies within the reach,
  has a sphere of radius `s` free above it, and that the caster can path to. Where no resident
  navmesh gives such a point, it sweeps a sphere of radius `s` from the caster toward the aim point
  and stands the summon where the sphere first meets a wall.
- Summon fade: over `fSummonedCreatureFadeOutSeconds` the renderer drops a growing share of the
  summon's pixels in a fixed screen pattern, so it is gone when the time ends. The magic readout
  shows each fading summon's share.
- Light: the renderer draws it as one more point light. On an actor it hangs from the light node of
  the effect's hit art, so an effect without loaded art shows none.
- Beast forms: the effect only puts the weapons away and stops the casts. Its script calls `SetRace`,
  which stores an `ActorRaceState` on the actor with the base that has the race. The shared leveled
  roller hands that race to each actor of the base.
- Held effects: `MagicCoordinator` keeps a `MagicHold` for each running Telekinesis, Grab Actor,
  and Guide effect. It begins and ends with the stored effect. The
  [rules](../../skyrim/physics/grab.md#magic-holds) are `TelekinesisPull` and `MagicHoldSpring`; the
  spring is the `GrabHold` of the player's own grab with other numbers.
- Grab Actor: the actor's ragdoll hangs by one body, and `DynamicBody.gravityScale` takes its weight
  away. The end goes through the same knockdown as a script's `PushActorAway`.
- A summon's portal: the save keeps the place on the actor that carries the effect. The elapsed time
  of the effect says how far the portal was, and the load steps the graph of its art that far.

## Cloak knock

When a cloak's spell lands, OpenSky pushes each target away from the cloak's holder at
`impactForce * fProjectileKnockMultBiped` (0.25), read as a Havok speed and scaled to units: about
875 units a second for Shield Charge. The push knocks the actor down as a ragdoll, the path
`PushActorAway` uses ([knockdown](../../skyrim/physics/ragdoll.md#knockdown)).

[WARNING] The speed scale is OpenSky's reading; no source gives it.
