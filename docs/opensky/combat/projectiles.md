---
type: Subsystem
title: Projectiles
description: How OpenSky runs one shot model for arrows and spells, the range settings it reads, and the impact query.
tags: [engine, combat, archery, projectiles, proj, gmst, magic]
---

# Projectiles

The game's projectile rules are on [the Skyrim page](../../skyrim/combat/projectiles.md).

OpenSky reads the `PROJ` gravity as a multiplier.

## The flight model

Projectiles advance on the same fixed step as dynamic bodies. So a shot from one pose lands in the
same place at 60 Hz and at 240 Hz. They are ordered by projectile number, which is creation order,
so two runs resolve hits in the same order.

Flight runs outside the walk-mode gate. An arrow in the air must finish its flight even if the
player switches to fly mode. It runs on the world update, so a frame paused by a menu moves
nothing.

## One shot model, two payloads

A spell projectile uses this same pipeline: the same integrator, fixed step, impact query, and
limits. Only what it carries and what it does on landing differ.

| | Arrow | Spell |
| --- | --- | --- |
| Costs | One `AMMO` from the quiver | Magicka, paid on release |
| Launch speed | `PROJ` speed x the draw fraction | `PROJ` speed |
| Aim ray | Camera forward, tilted up | Camera forward |
| On an actor | Health damage, and `OnHit` with the `WEAP` as `akSource` | The effect list, scaled by resistance |
| On a destructible object | The larger of the arrow's damage and its enchantment's health damage | The [health damage](../../skyrim/scripting/papyrus-destruction.md#spell-projectiles) of its effects |
| After impact | Sticks in the surface, at most 15 at once | Nothing stays |
| Provokes combat | Always | Only when the spell's effects are hostile |

The tilt lifts a bow shot above the crosshair to make up for arrow drop. A spell does not leave a
bow, so it flies straight down the aim ray. Healing a follower from range must not start a fight,
which is why provoking depends on the effects.

The aim ray is the camera's forward direction rotated up around the horizontal axis at right angles
to it. Rotating the ray, instead of adding to its pitch, means a shot aimed straight down tilts by
the same angle as a level one, instead of wrapping past vertical. A ray aimed exactly up has no
horizontal axis, and is left alone.

## Range settings

All three report the
source "UESP-documented default". They are still looked up, so a mod that adds one wins.

## Impact

Static geometry and actors use different queries.

- Static geometry uses the shape sweep ([dynamic body contacts](../physics/dynamic-narrowphase.md)).
  A vanilla arrow flies 3600 units a second, so one 1/120 s substep covers 30 units. A ray would be
  exact for an infinitely thin arrow. But `PROJ` has a `collisionRadius`, and honoring it is the
  difference between an arrow that clips a door frame and one that slides past. A sphere of that
  radius is swept along the step. A zero radius becomes a ray with no second code path.
- Actor capsules use the exact segment-to-segment test a melee swing uses. Each capsule is tested
  once against the whole step segment, not at sample points. So a thin actor cannot slip between
  two samples of a fast arrow.

Both run on the same segment and the nearer hit wins. An arrow passing an actor who stands behind a
wall hits the wall.

A projectile hits once, because it stops existing. The shooter is excluded by `ReferenceKey`, not
distance, because the first step starts inside the shooter's own capsule.

## After the impact

| Setting | What OpenSky does with it |
| --- | --- |
| `fCombatMissileStickDepth` | A stuck arrow sits this far past the contact point, along its flight |
| `fAttachedArrowAgeMax` | An arrow stuck in an actor comes out after this many seconds |
| `iArrowInventoryChance` | Percent chance an arrow that hits an actor joins its inventory |
| `sNoArrows`, `sNoBolts` | The HUD notice for a press with no arrow; the bow does not draw |

The roll uses a seeded random source, so a test replays it.

OpenSky reads the stick depth as how deep the shaft goes in. Where the `AMMO` model has its origin
is not confirmed, so the depth may need a sign or an offset once a capture shows the arrow.

An arrow stuck in an actor does not follow its bones, so it would float after the actor moves. The
age limit removes it after 10 seconds. A wall arrow has no age limit; only the cap of 15 removes it.

## Commands

- `openskycli archery --census` counts the `PROJ` records by `DATA` type.
