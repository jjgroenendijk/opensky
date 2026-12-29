---
type: Game Behaviour
title: Runes
description: Who sets off a rune spell, what its explosion reaches, how long it waits, and what a save keeps of it.
tags: [magic, projectiles, runes, saves]
---

# Runes

A spell whose effect carries the `MagicRune` keyword becomes a rune. UESP: a rune is "cast on a
surface and triggered like a proximity mine". How the cast picks its place is on
[spell delivery](spell-delivery.md#target-location-and-runes).

## Who sets it off

- Any living, loaded actor that is not a ghost, and whose relation to the caster is neutral or
  enemy. So a neutral person sets it off too.
- Allies, friends, and actors that the caster commands do not.
- The caster does not, because `iProjectileMineShooterCanTrigger` is 0 in the install.
- The radius is the `explosionProximity` of the effect's `PROJ`, 150 units for `RuneFireProjectile`.
  Outdoors it is multiplied by `fMineExteriorRadiusMult` (1.6).
- When the player is the victim, a perk can give a chance not to set it off. When that roll
  succeeds, this rune ignores the player for good.
- A cone, a spell projectile, a flame, or a beam that touches it sets it off too. Arrows and melee
  swings pass through it.

There is no arming delay: an actor that is already in range sets it off at once. `fMinesDelayMin`
(0.2 s) is the wait between the trigger and the explosion.

## What it does

The explosion of the `PROJ` goes off at the rune. Every actor inside the radius of the explosion takes
every entry of the spell. The caster and ghosts do not. The area of an entry is not tested.

Example: a fire rune lies on the floor. An enemy walks into its 150 units, and 0.2 s later it goes off.
A guard beside the enemy takes the fire damage as well.

## How long it waits

A rune has no age limit. A rune whose cell unloads is removed.

The player keeps at most `iMaxPlayerRunes` runes (1 in the install), after perk entry point 19
(Modify Max Placeable Mines), which no vanilla perk uses. A new one removes the oldest, and a rune
that is already gone goes first. An NPC has no limit.

## In a save

A rune that is loaded when the game is saved comes back after the load, from the player and from an
NPC. The save keeps:

- the caster, and the actor to blame;
- the spell, the explosion, the power, and the hand it came from;
- its age, and its countdown when it was already set off;
- the impact point, the direction and the material of the surface, and the object it stuck to.

Each of the player's runes counts for `iMaxPlayerRunes` again. When there are too many, the one with
the greatest saved age goes.
