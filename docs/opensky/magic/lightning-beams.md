---
type: Subsystem
title: Lightning beams
description: How OpenSky places and draws a Beam projectile, relaunches it while held, and fades it.
tags: [magic, projectiles, rendering]
---

# Lightning beams

The game's rules are on [the Skyrim page](../../skyrim/magic/lightning-beams.md).

- A held beam spell launches a bolt from the casting hand at once and then each relaunch
  interval. Its length comes from the spell's aim ray, the `PROJ` range long. The spell's hits
  still come from that ray once a second ([spell delivery](spell-delivery.md)).
- Each frame a shown bolt moves to the casting hand and turns with its caster's aim, the player's
  camera or an NPC's cast target. A caster that aims nowhere, such as Storm Call's activator, keeps
  the direction of the launch. The length never changes.
- The mesh library reads the `BeamEnd` height of each beam model once. The stretch then acts on each
  shape in its own space and on the height of cylinder emitters, so the nodes stay where they are.
  A model without the node is not stretched.
- A fire-and-forget beam still flies as a projectile to carry its hit, but draws nothing. Its
  bolt is drawn from the launch point, with its length from one ray at launch.
- The fade is a screen-door dissolve with the game's timing, as for
  [debris](../combat/explosions.md), and the light fades with it.
- `openskycli game state frame` lists the shown beams under `projectileVisuals.beams`.
