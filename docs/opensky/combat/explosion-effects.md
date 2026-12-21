---
type: Subsystem
title: Explosion effects
description: How OpenSky applies the screen effects of a close explosion and handles exploding body parts.
tags: [engine, explosions, image-space, combat, dismemberment]
---

# Explosion effects

The game's rules are on [the Skyrim page](../../skyrim/combat/explosion-effects.md).

OpenSky builds all three effects.

## In OpenSky

- The explosion's own modifier starts when the player is among the actors the blast reached, a blast
  without damage included. A wall that shields the player stops it too.
- The swap power uses the blast's radius in game units, with the spawner's scale already in it. The
  distance runs to the player's feet, or to the camera while the kill cam plays.
- The swap modifier is looked up by its fixed FormID in the load order. Like the game, a load
  order without that record shows no swap effect.

- Like the game, OpenSky does not roll for an explodable part. Only a decapitating blow cuts a
  body ([decapitation](../physics/ragdoll.md#decapitation)).
