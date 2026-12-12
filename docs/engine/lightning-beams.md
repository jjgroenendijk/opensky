---
type: Subsystem
title: Lightning beams
description: How a Beam projectile shows - placed at the casting hand, stretched along +Y to the
  hit point, faded by the PROJ fade, relaunched while held - and where Storm Call's bolt starts.
tags: [magic, projectiles, rendering]
---

# Lightning beams

A lightning spell's projectile has the type Beam ([spell delivery](spell-delivery.md)).

## Placement

A beam does not fly:

- Every frame it sits at the world position of the caster's casting node, the hand. With no
  casting node it sits at the shooter. With the "from origin" launch it keeps its own place.
- Every frame it turns with the caster's aim, pitch and heading, or with the node's aim. In
  first person the player's aim has a camera offset. The model's +Y points along the aim. The
  speed does not move it.
- At launch one ray runs from the beam along the aim, the `PROJ` range long. The world's edge
  and the cell's water height cut it. With "from origin" it starts 32 units forward. On a hit
  the beam's length is the distance to the hit point; with no hit it is the range. The ray runs
  once, so the bolt turns with the hand but keeps its length.
- The model is stretched along its own +Y by `length / Y` of its `BeamEnd` node. Each shape's
  +Y axis is scaled by that factor, and so is each particle system's cylinder emitter height.
  The `BeamEnd` and `AttachLight` nodes do not move. The stretch runs again each time the
  lightning grows a new shape.

| Projectile | Model | Speed | Range | Fade | Lifetime | Relaunch | Impact force |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `ShockBoltAim` (Lightning Bolt) | `Magic\LightningBolt02.nif` | 20000 | 3000 | 0.5 | 0.35 s | 0.15 s | 7 |
| `ShockBoltAimChain` (Chain Lightning) | `Magic\LightningBolt02.nif` | | | 0.6 | 0.4 s | | 10 |
| `ShockBoltAimStorm` (Storm Call) | `Magic\LightningBolt03.nif` | 90000 | 6000 | 0.5 | 0.35 s | 0.15 s | 56 |

Example: Lightning Bolt aimed at a wall 1,200 units away. `BeamEnd` sits at Y 512, so the model
is stretched by 1200 / 512 = 2.34.

## How long a beam shows

- A concentration beam (Lightning Bolt) is at full alpha until its age passes 2 × the `PROJ`
  relaunch interval, 0.3 s. Then its alpha falls by the frame time / the `PROJ` fade, so it is
  gone 0.5 s later, at about 0.8 s.
- A fire-and-forget beam (Storm Call) starts to fade at launch and is gone after the fade, 0.5 s.
- While the spell is held, a new beam launches every relaunch interval, so about 5 bolts overlap.
- The alpha goes to every material of the model and only ever lowers it. The light fades by the
  same alpha. At alpha 0, once its impacts are done, the beam is removed. A beam older than 5 s
  is always removed. The `PROJ` lifetime does not end a beam.

One Lightning Bolt cast over time:

```mermaid
gantt
    dateFormat x
    axisFormat %S.%L s
    section First bolt
    Full alpha             :0, 300
    Fading                 :300, 800
    section Second bolt
    Full alpha             :150, 450
    Fading                 :450, 950
```

## The model

`LightningBolt02.nif` holds three strands, each a lightning controller, a `BeamEnd` node at
(0, 512, 0), and an `AttachLight` node at (0, 200, 0):

| Strand | Subdivisions | Branches | Length | Width | Child width | Arc offset | Fades | Active |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A | 6 | 0, variation 1 | 512 | 14 | 0.75 | 15 | child bolts only | 0 to 0.5 s |
| B, C | 6 | 1, variation 1 | 512, variation 30 | 5 | 0.5 | about 20 | main and child | 0 to 1.4 s |

Keyed float curves drive the generation, mutation, and arc offset over time, and the game
samples them each frame. Generation and mutation make the shape regenerate and drift; one
generation curve goes from 15 to about 18 at 0.125 s and to 45 at 0.5 s. Curve-driven
subdivision and branch counts round to whole numbers. The shader's alpha and colour curves run
about 1.33 s. The bolt tree is on the [particles](../rendering/particles.md#lightning) page.

## Storm Call

Storm Call's bolt comes from a script on the self effect:

- At the start, an invisible activator is placed at the target, or the caster, plus a random
  ±1500 in X and Y and 3584 in Z.
- The first bolt comes after 3 s plus a random 0 to 3 s; then one every random 3 to 6 s.
- Before each bolt, the activator moves a random ±512 in X and Y from that base, at the same
  height. It then casts `StormCallLightningBolt01` (aimed, fire and forget, projectile
  `ShockBoltAimStorm`) at the target.
- "Do not hit the caster" is on by default. When the target is the caster, the aim goes to a
  miss marker within ±1500 of the player. With the "super miss" option, a marker within 300
  units is pushed 600 away.

So the bolt starts 3584 units up, and the beam's ray runs from there toward the target.

## In OpenSky

- A held beam spell launches a bolt from the casting hand at once and then each relaunch
  interval. Its length comes from the spell's aim ray, the `PROJ` range long. The spell's hits
  still come from that ray once a second ([spell delivery](spell-delivery.md)).
- A fire-and-forget beam still flies as a projectile to carry its hit, but draws nothing. Its
  bolt is drawn from the launch point, with its length from one ray at launch.
- The bolt follows the casting node, but keeps the direction it had at launch.
- Every beam model is stretched by `length / 512`, the `BeamEnd` Y of the vanilla models,
  instead of reading the node. The whole model is scaled along +Y, so the nodes move too.
- The fade is a screen-door dissolve with the game's timing, as for
  [debris](../formats/explosions.md), and the light fades with it.
- `openskycli game state frame` lists the shown beams under `projectileVisuals.beams`.
