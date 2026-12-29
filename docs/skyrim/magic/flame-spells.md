---
type: Game Behaviour
title: Flame spells
description: "How a held flame spell or a dragon's breath works: the relaunches and rays, damage over time, impacts and hazards, the flame model, its light and sound, and how it ends."
tags: [engine, magic, projectiles, shouts]
---

# Flame spells

A concentration spell whose `PROJ` has the type flame, such as Flames, Frostbite, or a dragon's
breath, keeps one flame alive while it is cast. A shout uses the same path as a hand, for the player
and for an NPC.

```mermaid
stateDiagram-v2
  [*] --> Live: spell fires, first launch
  Live --> Live: relaunch interval passes, 4 rays
  Live --> [*]: release, cast time over, interrupt, or no magicka
```

## Launches

The first launch comes when the spell fires. The next ones follow the relaunch interval of the
`PROJ`, and each reuses the flame that is there. The timer, the 4 rays, their length, and their
start are on the [held flames](../scripting/papyrus-destruction.md#held-flames) section. The rays
use the direction of the flame.

The rays use the collision layer of the `PROJ`, or the spell layer when it names none, as every
dragon fire does. On the spell layer:

| Stops a ray | Lets it through |
| --- | --- |
| Buildings, moving ones too, and the real shape of stairs | The smooth ramp that helps feet on stairs |
| Terrain and trees | Small debris and water |
| Large debris, clutter, props, and weapons | Large transparent objects |
| Invisible walls, wards, and traps | |
| Living and dead actors | |

A flame has no moving body that touches things: it hits only with these rays, and the `PROJ` speed
has no effect. Each ray stops at its first valid hit. The rays never count the shooter, the mount
it rides, or a ghost. They always pass small transparent objects, with or without the `PROJ` flag for
it. The furniture or perch the shooter sits
on is not left out, so a breath can hit its own perch.

## Effects on an actor

Any of the 4 rays can hit an actor, also one that the caster does not aim at or fight. [Who may be
harmed](spell-delivery.md#who-may-be-harmed) then decides whether it hurts. An actor counts once per
launch, so one launch reaches at most 4 actors. The actor gets every effect of the spell in the same
update, after a ward took its part. Its [conditions](held-spells.md#conditions-while-it-is-held) still
decide.

A launch does not give the full magnitude. It renews one running effect:

1. The first hit adds the effect.
2. A later hit of [the same effect](held-spells.md#the-same-effect) sets its elapsed time to 0. For
   this damage the hand counts too.
3. In each frame the actor loses magnitude × frame time.
4. The effect ends when its elapsed time reaches its duration plus the `MGEF` taper duration.

Flames in both hands are two effects, and they add up. In the taper the magnitude is
magnitude × taper weight × (time left / taper duration) ^ taper curve.

| | Flames | `VoiceDragonFire01` |
| --- | --- | --- |
| Magnitude per second | 8 | 20 |
| Relaunch interval | 0.175 s | 0.1 s |
| Duration of the effect | 1 s | 1 s |
| Taper duration, weight, curve | 0.1 s, 0.3, 2 | 1 s, 0.3, 2 |
| Damage after the last hit | 8 + 0.08 | 20 + 2 |

Example: Flames held for 1 s on one actor hits last at about 0.92 s. The damage is
8 × (0.92 + 1) + 0.08, about 15.4. An actor that stands in `VoiceDragonFire01` for its whole 2.4 s
takes 20 × (2.35 + 1) + 2, about 69. The taper numbers are for very short frames. The
[real sum](active-effects.md#tapering) is a little lower. Resistance and difficulty are not in
these numbers.

An object with destruction data takes the full magnitude at every launch instead.

## Impacts

One launch shows one impact, not one per ray. A ray that hit an actor or another reference is taken
first, in the order of the rays: the three of the ring, then the middle one. Ground without a
reference is taken only when no ray hit a reference. The impact data set of the `MGEF`, or of its
dual cast data for a dual cast, and the exact material of the surface pick the `IPCT`. It gives the
effect model, the decal, the sound, and the hazard. The hit event for scripts goes to that one
reference.

For a shooter other than the player, a low frame rate leaves out the effect model and the decal. Far
from the camera the decal and the sound are left out.

A flame explodes only when its `PROJ` has the explosion flag (`0x02`). No vanilla flame has it, so
the `FireBallExp01` of `DragonFireProjectile02` is never used.

## Hazards

These hazards hurt only [actors hostile to the caster](hazard-targets.md#whom-it-leaves-out).

The shown impact leaves a hazard when its `IPCT` names one, by these rules in order:

1. A concentration spell places none within `fHazardMinimumSpawnInterval` (0.1 s) of the last one.
   The whole game shares this clock.
2. None is placed near a live hazard of the same type and the same creator. Near means: distance² is
   less than (radius × 22)² × 0.8.
3. The `HAZD` limit counts only the player's hazards. At the limit the oldest one is removed.

A hazard lives for the `HAZD` lifetime, and for ever when that is 0. The hazards below have no end
sequence, so they go at once ([hazard looks](hazard-looks.md#the-end)).

| Hazard | From | Radius | Life | Limit |
| --- | --- | --- | --- | --- |
| `FireDragonHazard` | Dragon fire | 12 (264 units) | 7 s | None |
| `FireLgLongHazard` | Flames on wood and similar | 3 (66 units) | 7 s | 12 |
| `FireLgShortHazard` | Flames | 3 (66 units) | 2 s | 12 |
| `FireSmLongHazard` | Flames on cloth and similar | 1.8 (40 units) | 7 s | None |
| `FireSmShortHazard` | Flames on stone and similar | 1.8 (40 units) | 1.8 s | 12 |

Example: dragon fire leaves its hazards at least 236 units apart, 264 × √0.8.
`MAGDragonFireImpactSet` leaves them on sand, stone, dirt, wood, gravel, glass, ice, metal, snow,
mud, and grass. The set has an impact without a hazard for
water, but a ray never hits water. Skin and stairs are not in the set.

## The model

The model hangs on no bone. The game puts it on the casting node in every frame, or on the
shooter's root without such a node. It turns with the actor's aim heading and pitch, with no roll.
For a race with `aimsFromMagicNode` the heading and the pitch are those of the node's Y axis,
again with no roll ([shouts](shouts.md#the-target)). The scale is 1, or that of a dual cast; the
scale of the actor or of the node is not copied. The projectiles update before the actors'
animation, so the node is where the last animation step left it. In first person the player's
flame also gets the camera's offset. The direction of the hand itself is not used, in third person
either. What the rays hit does not shorten, move, or hide the model.

After each launch the game writes `fFlameProjectileLength` to the graph of the flame model: the
shortest ray hit distance divided by the range, and 1 when nothing was hit. `FireSprayFX01.nif` and
`IceSprayProjectile01.nif` use the graph `Magic\SprayRange`, which blends the sequence `mSprayLong`
at that weight with `mSprayShort` at 1 minus it. The sequences move the emitters: up to 800 units
out in the long one, and up to 110 in the short one. The length is read in every update, and the
[same shares](../animation/object-animation.md#blended-sequences) apply to the emitter values: in
`FireSprayFX01.nif` the particle life goes from 0.033 s (short) to 0.267 s (long), and the speed
from 1500 to 2550. `MAGdragonFire01.nif` and `MAGdragonFrost01.nif` do not read the length. The
particles of the dragon fire fly in world space, so they do not turn with the head after their
birth.

`FireSprayFX01.nif` also has five [add-on nodes](../formats/nif-extra-data.md#add-on-nodes): index
5, sparks, under `Mover00` and `Mover01`, and index 34, flames, under `Mover03` to `Mover05`. Their
particles are born at the moving nodes and then fly in world space. They stop when the flame is
hidden.

## Light and sound

The `PROJ` light and sound start once, when the model has loaded, and a relaunch does not start them
again. The light hangs on the model's node `AttachLight` when it has one. Flames, Frostbite, and
dragon fire have no `PROJ` sound; their loop comes from the `MGEF` sounds, through the caster.

## The end

The flame is removed at once, with its light and its sound, when the cast ends: at a release, at the
end of the cast time, at an interrupt, and when the magicka runs out. There is no fade, and the fade
duration of the `PROJ` is not used.

A flame that nobody removes ends by its age, the time since its last launch. Above 0.3 s its model
is hidden, and above 1.0 s it is removed. A new launch sets the age to 0 and shows it again.

## Dual casting

Two single casts are two flames. A dual cast is one flame. It stands on the left
casting node, `NPC L MagicNode [LMag]`, of the body that shows. The range, the
interval, and the rays stay the same, and the model grows by the `MGEF` dual cast scale, 1.0 for
Flames. The damage per second is 2.2 times as high with the vanilla settings, when the `MGEF` says
that power affects magnitude.
