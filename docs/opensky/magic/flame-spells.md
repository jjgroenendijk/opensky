---
type: Subsystem
title: Flame spells in OpenSky
description: How OpenSky launches, draws, and lights the flame of a held spell or a breath.
tags: [magic, projectiles, shouts]
---

# Flame spells

The game's rules are in [flame spells](../../skyrim/magic/flame-spells.md). One path serves a spell
in a hand and a concentration shout, for the player and for an NPC.

```mermaid
flowchart LR
  Hands[Concentrating hands] --> Held[HeldFlames]
  Voices[Breathing voices] --> Held
  Held -- 4 rays, when due --> Runtime[ProjectileRuntime.launchFlame]
  Runtime -- length share --> Held
  Held -- LiveFlame, every frame --> Effects[EffectsCoordinator]
  Effects --> Model[Model, light, and graph]
```

## Who does what

- `MagicHeldMagicAdapter.HeldFlames` keeps the timer and the last length of each flame, by caster
  and hand. A breath has no hand. It works out where the flame stands, because only the session
  knows the bones, the aim, and the race.
- `ProjectileRuntime.launchFlame` casts the rays and lands them through the same code as a bolt, so
  wards, impacts, hazards, and object damage follow the rules of every other projectile. It makes
  no live projectile, because a flame has no body in flight.
- `CasterRuntime` gives an aimed concentration spell with a flame no target of its own. Without this
  rule the aim ray and the flame would both apply the spell.
- `EffectsCoordinator` draws the flames beside the effect models. Each `LiveFlame` has its own
  instance id, so its particles go on between launches.
- `EffectGraphWorldAdapter` runs the graph of the flame's model and writes
  `fFlameProjectileLength` to it before each step.

A flame that is not in the list of a frame is gone in that frame, with its light. Its particles have
no fade.
