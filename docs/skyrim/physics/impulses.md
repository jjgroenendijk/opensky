---
type: Game Behaviour
title: Impulses, knockback, and splashes
description: How hits, explosions, and projectiles push actors and loose objects, how a fast heavy object
  hurts, and where things splash into water, with the game settings each rule reads.
tags: [engine, combat, physics, water]
---

# Impulses, knockback, and splashes

A push moves an actor along the ground on its capsule, or gives a loose object (a dynamic
body, see [dynamic bodies](dynamic-bodies.md)) an impulse. An impulse is a sudden
change of momentum, in kilogram units per second. It wakes a resting body and all that
touches it ([how bodies come to rest](rest.md)).

Sources: the setting values come from the install. A setting
the install does not define keeps its default from the CK wiki settings list
(<https://ck.uesp.net/wiki/Category:Settings>) or the UESP page
"Skyrim Mod:Mod File Format/GMST/Defaults". The CK wiki pages
`fKnockdownCurrentHealthThreshold` and `fKnockdownBaseHealthThreshold`
(<https://ck.uesp.net/wiki/FKnockdownCurrentHealthThreshold>) say what the two thresholds
mean. The RACE flags
"Not Pushable" (0x400) and "No Knockdowns" (0x400000) come from UESP
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/RACE>).

## Hits

A melee hit that lands and does not kill knocks its target back, away from the attacker.
A blocked hit takes no push, and neither does a race with the "Not Pushable" flag.
A ranged hit pushes no actor; its knock values push loose bodies only.

- The push covers `(damage * fKnockbackDamageMult + fKnockbackDamageBase) *
  (fKnockbackAgilMult * 50 + fKnockbackAgilBase)` units, at most `fKnockbackForceMax` (128),
  in `fKnockbackTime` (0.3) seconds. The 50 is a fixed agility, because Skyrim has no
  agility attribute.
- The hit knocks down when its damage is over `fKnockdownBaseHealthThreshold` (75) percent of
  base health.
- Otherwise, when its damage is over `fKnockdownCurrentHealthThreshold` (50) percent of
  current health, it rolls a per-mille chance of `(damage * fKnockdownDamageMult (0.3) +
  fKnockdownDamageBase) / (fKnockdownAgilMult * 50 + fKnockdownAgilBase)`, at most
  `fKnockdownChance` (0.25).

Example: a 20 point swing pushes `(20 * 5 + 50) * 0.6 = 90` units in 0.3 seconds. On an actor
with 30 of 100 health it knocks down with a chance of `20 * 0.3 / 50 = 0.12`.

A knockdown ragdolls the actor ([knockdown](ragdoll.md#knockdown)). Each body gains the
slide speed over 69.99, in Havok metres a second.

## Explosions

An explosion's damage falls off as `1 - (d / R)^2` at distance `d` in radius `R`. Its push
does not fall off: every loose body in the radius takes the same push.

- The impulse is `force * fGameplayImpulseScale (150) * fGameplayImpulseMult<kind>`, in
  game units. The kind comes from the body's collision layer: `L_PROPS` uses `...Prop`
  (0.1), `L_DEBRIS_LARGE` uses `...DebrisLarge` (1), the trap layers use `...Trap` (0.15),
  the biped layers use `...Biped` (0.04), and every other layer uses `...Clutter` (1). The
  layer numbers are the install's `COLL` record indices.
- A body lighter than `fGameplayImpulseMinMass` (5 kg) takes `mass / 5` of it. The object the
  projectile struck takes `fExplosionSourceRefMult` (3) times the force. No impulse passes
  `fExplosionMaxImpulse` (8000).
- The push points away from the blast centre, times `fExplosionForceMultLinear`. A biped body
  adds `fExplosionForceClutterUpBias` (0.5) upward. Each axis of the turn is a random part of
  the impulse, from minus to plus, times `fExplosionForceMultAngular`.
- The `EXPL` flags pick how a blast treats actors: 0x4 always knocks them down, 0x8 knocks
  them down by the hit formula above with the blast's damage, and a blast with neither does
  not knock. An actor knocks down only where the falloff is over
  `fExplosionForceKnockdownMinimum` (0.15).

Example: a force of 6 pushes a 10 kg crate with `6 * 150 = 900` kilogram units per second at
any distance in the radius.

## Projectiles

A projectile that strikes a loose body pushes it along its flight by the `PROJ` impact
force times `fProjectileKnockMultClutter` (0.15), `...Prop` (1), or `...Trap` (0.05).
`fProjectileKnockMinMass` (5 kg) works as `fGameplayImpulseMinMass` does. No large-debris
setting exists, so large debris moves as clutter.

## Physics damage

A loose body hurts an actor when the physics simulation reports a collision between the body and
the actor's collision. Nearness alone does nothing: the test runs only on a real contact event.

The damage depends on the body's mass and speed. The speed is the length of the body's velocity,
not only the part along the contact normal, in game units per second. The actor's own movement in
the same direction is taken away first, so an actor that runs away from the body is hit less hard.
An actor that moves toward the body adds no speed. For example, a body moves at 700 and the actor
at 300 in the same direction. The speed is 400, so there is no damage.

| Body mass | Tier damage |
| --- | --- |
| Below 20 | 0 |
| 20 up to 50 | 1 |
| 50 up to 100 | 5 |
| 100 or more | 10 |

The damage is the tier damage times (1 + 0.0001 × speed) when the speed is greater than 500 units
per second, and 0 otherwise. For example, a 100 kg body at 600 units per second does
10 × 1.06 = 10.6 damage. At exactly 500 it does none. The lightest tier's 20 is set by
`Skyrim.esm` (`GMST` `0010C1C3`); without it the tier starts at 10.

A contact does no damage when:

- the body has no mass, so its tier damage is 0;
- the body belongs to the struck actor itself;
- the body belongs to another actor of some kinds; such a contact goes to the actor-to-actor push
  instead;
- the struck actor is the player and the player threw the body with telekinesis. The body keeps a
  mark from the throw, and while it has the mark it never hurts the player. The mark goes away
  later, for example at a hit. NPCs have no such test, so the same body can hurt them.

Whether one contact hurts once or every frame while the two touch is not known.

A second rule handles a contact between a body and a reference that is not an actor. It runs for
each side of the pair, and only when the struck reference is destructible. Here the speed is the
closing speed along the contact normal, the other body's mass counts, and a body with no mass counts
as 10,000, the top tier. Its 500 is in metres per second of the physics engine, about 35,000 game
units per second, so this damage does not happen in play
([physics impacts](../scripting/papyrus-destruction.md#physics-impacts)). The same contact sends an
impact event only when the separating speed times 69.99 is at least 60, except between some
collision layer pairs.

For the second rule, the struck reference must also not be destroyed and not be an actor. Neither
side may be a projectile.

```mermaid
flowchart TD
    C[Physics contact event] --> A{Struck reference is an actor?}
    A -- yes --> O{Body is the actor's own, or another actor's?}
    O -- yes --> N[No damage]
    O -- no --> S{Speed above 500?}
    S -- no --> N
    S -- yes --> D[Tier damage times 1 + 0.0001 x speed]
    A -- no --> F{Struck reference is destructible?}
    F -- no --> N
    F -- yes --> P[Closing speed and the other body's mass; no mass counts as 10,000]
```

## Water

Water comes from the water boxes of the resident cells: cell water, placed water such as rivers,
and current planes ([water physics](water-physics.md)). No loose body splashes in dangerous
water.

- A loose body that crosses the surface, up or down, shows `sSplashParticles` there. A key
  that first appears under water does not splash, because it may have loaded there. A body
  that does not move up or down does not splash.
- Its splash value is its mass plus `fSplashSoundVelocityMult` (0.05) times its vertical
  speed, times `fSplashSoundOutMult` (0.5) when it leaves the water. A value over
  `fSplashSoundHeavy` (35) plays `CWaterLarge` at scale `fSplashScale1` (1), over
  `...Medium` (20) `CWaterMedium` at `fSplashScale2` (0.75), and over `...Light` (5)
  `CWaterSmall` at `fSplashScale3` (0.4). A lighter body splashes in silence.
- At most three of these particles show at once ([shared splash models](#shared-splash-models)).
- Each splash starts two [ripples](../rendering/water.md#rain-and-wading) at the same point,
  whatever its size. The splash of an explosion starts none.
- Two splashes of loose bodies or dead bodies keep `fSplashSoundTimer` (0.25) seconds apart. The
  timer and `fSplashSoundOutMult` do not apply to living actors.
- A living actor splashes by its own rule ([walk mode, other water
  reactions](../world/walk-mode.md#other-water-reactions)): its size is the radius of its 3D's world
  bound, against the same thresholds, with no mass and no race. Its first particle shows at the
  water height; its size splash plays and shows at its feet. It makes no splash when it comes out.
- An explosion splashes when the surface is higher than its centre plus
  `fExplosionWaterRadiusRatio` (0.1) of its radius. The splash shows
  `sExplosionSplashParticles` at radius over `fExplosionSplashRadius` (250) of its size.
  `Update.esm` sets that model to `FXEmptyObject.nif`, so nothing shows in the unmodded game.
- An actor in water that flows at `fWaterKnockdownVelocity` (5) times its size factor or
  faster, in Havok units per second, is knocked down along the flow, once per entry. The factor is
  `fWaterKnockdownSizeSmall` (0.6), `...Normal` (0.75), `...Large` (1.25), or
  `...VeryLarge` (1.5), by the RACE `DATA` size. The fastest vanilla water type,
  `RiverWaterFlowSE`, flows at about 2.8, so nothing in the unmodded game passes.

### Shared splash models

The game prepares three objects of the model `sSplashParticles` names, `Effects\waterSplash.nif`. The
splashes of actors, loose bodies, dead bodies, and [cone
projectiles](../magic/spell-delivery.md) use only these. An impact record with the same model uses
them too, such as the vanilla `PHYWaterSplashImpact` of an arrow that hits water.

- An effect takes the first free object. When all three are in use, its particle does not show, also
  not later. The sound and ripple of a splash, and the sound and decal of an impact, still come.
- A splash holds its object for 1.0 s. An impact holds it for its effect duration, or else for the
  longest animation of the model, at least 0.1 s.
- Two effects that start in the same update take the same object. The later one places it, so only
  that one shows. An actor's fall starts two splashes at once, and only the one at the feet shows.
- An effect that ends takes its object out of the scene, also when another effect shares it. So an
  impact that shares an object with a splash disappears after 1.0 s.
- The splash of an explosion, and an impact with any other model, has no such limit.

Six more settings name a model the game prepares in the same way, for impacts that use that file:
`sBloodParticleDefault`, `sBloodParticleMeleeDefault`, `sDismemberParticleDefault`,
`sDismemberRobotParticleDefault`, `sImpactParticleWoodDefault`, and `sImpactParticleMetalDefault`.
They name no file in the unmodded game. The path is compared whole. Letter case, the kind of slash,
and anything up to `meshes\` do not count.

Example: four barrels fall into a lake, 0.25 s apart. The first three show a splash. The fourth falls
0.75 s after the first, so all three objects are in use, and it makes only its sound and ripples.
