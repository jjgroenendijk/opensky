---
type: Subsystem
title: Explosion and debris records in OpenSky
description: How OpenSky detonates explosions and uses the EXPL and DEBR records.
tags: [format, plugin, magic]
---

# Explosion and debris records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/explosions.md).

## Runtime

The game's own rules are on the
[explosions](../../skyrim/combat/explosions.md) page. On detonation OpenSky:

1. Damages every actor but the shooter whose capsule axis is within the radius. A wall between
   the blast and the actor shields it, unless the record has Ignore LOS. Damage is the full
   `DATA` damage times `1 - (d / R)^2`, at distance `d` in radius `R`
   ([impulses](../../skyrim/physics/impulses.md#explosions)). It also grows with the shooter's
   skill: times `1 + 0.5 x skill / 100` for the player, `1 + 2 x skill / 100` for an NPC.
2. Plays sound 1 and sound 2 at the center.
3. Shows the `MODL` model at the center for 2 s.
4. Starts the `MNAM` image-space modifier when step 1 reached the player. Its strength is
   `1 - (d / r)^2`, 0 at the image-space radius `r`, measured to the player's feet.
5. Casts the `EITM` enchantment on every actor it reached, from the shooter. The
   shooter can be one of them, unless the enchantment is hostile
   ([explosions in the game](../../skyrim/combat/explosions.md#damage)).
6. Places the placed object at the center, with the explosion's rotation: a `HAZD` spawns a
   hazard and a `PROJ` is launched as one projectile along that rotation, with no shooter. A
   `DEBR` becomes a plain reference and throws no pieces, as in the game.
7. Lights the blast with the `DATA` light for the same 2 s, fading out linearly.
8. Plays the `DATA` impact data set at the center, as an impact on the ground with no
   material: its model, decal, and sound.

A projectile with the alternate-trigger flag also detonates in the air: when its flight time
reaches the `PROJ` explosion timer, or when an actor other than the shooter comes within the
proximity distance. Such a projectile leaves no stuck arrow.

Choices and limits:

- The spawn projectile is not used. The game resolves its FormID at load and never reads it
  again, so it changes nothing there either.
- The light's 2 s and its fade, and the impact on no material, are OpenSky's choices.
- On the install, an `EXPL` placed object is a `HAZD` 4 times, an `ACTI` 11 times, an `EXPL`
  once, and another type 23 times. None is a `DEBR`. Placed objects of other types are
  counted and skipped.

## Debris

A physics debris piece takes its body from its model's collision, at the spawn's size. No cell
owns the body: each piece keeps its own, which steps on the surfaces a ragdoll falls on, and no
save holds it. The piece fades through the blended pass, as a
[sky static](../../skyrim/sky/weather-events.md#sky-statics) does.
