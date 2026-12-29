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

Projectiles advance once per frame, as in the game, and not on the fixed step of the dynamic bodies.
They are ordered by projectile number, which is creation order, so two runs with the same frame times
resolve hits in the same order.

Flight runs outside the walk-mode gate. An arrow in the air must finish its flight even if the
player switches to fly mode. It runs on the world update, so a frame paused by a menu moves
nothing.

## One shot model, two payloads

A spell projectile uses this same pipeline: the same integrator, update, impact query, and
limits. Only what it carries and what it does on landing differ.

| | Arrow | Spell |
| --- | --- | --- |
| Costs | One `AMMO` from the quiver | Magicka, paid on release |
| Launch speed | `PROJ` speed x the draw fraction | `PROJ` speed |
| Aim ray | Camera forward, tilted up | Camera forward |
| On an actor | Health damage, and `OnHit` with the `WEAP` as `akSource` | The effect list, scaled by resistance |
| On a destructible object | The larger of the arrow's damage and its enchantment's health damage | The [health damage](../../skyrim/scripting/papyrus-destruction.md#spell-projectiles) of its effects |
| After impact | Sticks, bounces, or vanishes | Vanishes, or sticks when its `IPCT` says so |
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
  A vanilla arrow flies 3600 units a second, so one update at 60 Hz covers 60 units. A ray would be
  exact for an infinitely thin arrow. But `PROJ` has a `collisionRadius`, and honoring it is the
  difference between an arrow that clips a door frame and one that slides past. A sphere of that
  radius is swept along the step. A zero radius becomes a ray with no second code path.
- Actor capsules use the exact segment-to-segment test a melee swing uses. Each capsule is tested
  once against the whole step segment, not at sample points. So a thin actor cannot slip between
  two samples of a fast arrow.

`ProjectileCollisionLayers` works out the Havok layers that stop a `PROJ` once, as its profile is made.
The sweep then leaves out every shape on another layer, so a flame does not read the `COLL` records
on each update.

Both run on the same segment and the nearer hit wins. An arrow passing an actor who stands behind a
wall hits the wall.

A projectile hits once, because it stops existing. The shooter is excluded by `ReferenceKey`, not
distance, because the first step starts inside the shooter's own capsule.

## After the impact

| Setting | What OpenSky does with it |
| --- | --- |
| `fCombatMissileStickDepth` | A stuck arrow sits this far past the contact point, along its flight |
| `fAttachedArrowAgeMax` | An arrow in an actor starts to fade after this many seconds |
| `iArrowInventoryChance` | Percent chance an arrow that hits an actor joins its inventory |
| `sNoArrows`, `sNoBolts` | The HUD notice for a press with no arrow; the bow does not draw |

The roll uses a seeded random source, so a test replays it.

What is left of a shot is one of three things:

| What | How OpenSky keeps it |
| --- | --- |
| An arrow in the world | A spawned `AMMO` reference that draws the `PROJ` model. A bounced one has a loose body, a stuck one does not |
| An arrow or a missile in an actor | A picture with no reference. It keeps its pose from the struck node, so it moves with the body |
| A missile in the world | The same picture, with a fixed place |

The spawn stores the model, so an arrow looks the same after a load.

The [trail](../../skyrim/combat/projectiles.md#the-types) belongs to the flight model. While it
must not show, the renderer draws a copy of the mesh without its add-on nodes, the same copy that a
landed arrow uses.

A stuck arrow keeps its pose from the object it is in, or from the moving part, such as one leaf of
a door. Each frame that moves the object, the renderer gets a new pose for the arrow. When the
object comes to rest, the place goes into the world state, so a save and the crosshair find the
arrow there. Without a pose the object is gone, and the arrow goes too.

## Commands

- `openskycli archery --census` counts the `PROJ` records by `DATA` type.
