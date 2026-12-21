---
type: Game Behaviour
title: Explosion effects
description: The screen effects a close explosion applies, and how a killing hit can blow off or cut off a body part.
tags: [game, explosions, image-space, combat, dismemberment]
---

# Explosion effects

An explosion near the camera can show two screen effects: its own image space modifier, and a
fixed "swap" effect from the master file. A killing hit can also blow off a body part that is
marked as explodable.

## Radius

1. Take the `EXPL` radius. Multiply by 22, unless `DATA` flag bit `0x01` is set.
2. When the explosion comes from a magic effect with an area above 0, use area x 22 in place of
   step 1.
3. Multiply by the scale.

| Source | Scale |
| --- | --- |
| Projectile | The projectile's own scale, normally 1 |
| Dual cast projectile whose explosion takes the dual cast scale | The effect's dual cast scale |
| Explosion of a spell hit without a projectile | 1, or the dual cast scale |
| Script, trap, destruction stage, footstep | 1 |

The same radius is used for the damage of the explosion.

## The explosion's own image space

The `EXPL` `MNAM` image space modifier applies when the player is one of the explosion's
targets. The player does not need to take damage: the damage radius can be smaller. Its radius r is
the `EXPL` image space radius, x 22 by the same flag, x the same scale. The magic effect's area is
not used here. Its strength is 1 − (d / r)², where d is the distance to the player, not to the
camera. A radius of 0 gives strength 1, and at strength 0 nothing applies. The swap flag below does
not block it.

## The swap effect

The check runs at the explosion's first update.

1. Power = 1 − (d / R)² when d ≤ R, else 0. d is the distance from the player, or from the camera
   while the kill camera plays. R is the [radius](#radius) of the explosion.
2. When the power is above the threshold, a fixed image space modifier applies at strength 1. The
   threshold is `fExplosionImageSpaceSwapPower`: 0.6 in the program, and 0.75 in `Skyrim.esm`.
3. An explosion whose `DATA` flags have bit `0x40` (Ignore Image Space Swap) skips step 2.

The game finds the modifier by the fixed FormID `0x00000166`. No shipped master holds a record with
that FormID: not `Skyrim.esm`, `Update.esm`, the three DLC masters, or the Creation Club masters.
So in the shipped game the lookup finds nothing, and no swap effect shows. A plugin that adds an
`IMAD` with that FormID turns it on.

Example: a projectile explosion with a `DATA` radius of 200 and no flag `0x01` has R = 4400 units.
At 1760 units the power is 1 − 0.16 = 0.84. That is above 0.75, so the swap applies. At 2200 units
the power is exactly 0.75, which is not above it, so it does not.

```mermaid
flowchart TD
    X[Explosion goes off] --> P{Player is a target?}
    P -- yes --> I[Apply MNAM at 1 − d/r squared,<br/>or 1 when r = 0]
    P -- no --> S
    I --> S{DATA flag 0x40 set?}
    S -- yes --> End[Done]
    S -- no --> W[power = 1 − d/R squared, or 0 past R]
    W --> T{power above the threshold?}
    T -- no --> End
    T -- yes --> F[Apply the fixed swap modifier at strength 1] --> End
```

## Exploding body parts

A killing hit on a body part marked Explodable in its `BPTD` record rolls r, a whole number from 0
to 99.

- If the part's chance is marked absolute, the part explodes when r is below its explode chance.
  A chance of 100 or more always explodes.
- Otherwise, it explodes when r is below the game's explode percentage (75) × the part's
  chance / 100.
- A part that does not explode is cut off when r is below the game's dismember chance (50).

The game only marks the hit with the result. Nothing in the game acts on the mark, so no part
explodes or is cut off this way. Decapitation is a separate path that does not use this roll
([decapitation](../physics/ragdoll.md#decapitation)).

Vanilla data has no explodable part, so a test needs a synthetic record.

```mermaid
flowchart TD
    K[Killing hit on a body part] --> E{Part is Explodable?}
    E -- no --> O[Not covered here]
    E -- yes --> R[Roll r from 0 to 99]
    R --> A{Chance marked absolute?}
    A -- yes --> A1{r below the part's chance,<br/>or chance at least 100?}
    A -- no --> A2{r below explode percent<br/>× part chance / 100?}
    A1 -- yes --> Boom[Part explodes]
    A2 -- yes --> Boom
    A1 -- no --> C{r below the dismember chance?}
    A2 -- no --> C
    C -- yes --> Cut[Part is cut off]
    C -- no --> Keep[Body stays whole]
```
