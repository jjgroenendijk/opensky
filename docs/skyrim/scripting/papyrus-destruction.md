---
type: Game Behaviour
title: Papyrus destruction
description: How a base form with DEST data breaks in stages: the record data, the stage rule, the
  damage sources, actors, and projectiles.
tags: [engine, papyrus, destruction]
---

# Papyrus destruction

A base form with `DEST` data, such as an activator or a moveable static, can break in stages.
Scripts drive it with `DamageObject`, `SetDestroyed`, `ClearDestruction`, and
`GetCurrentDestructionStage`, and they hear a change through
`OnDestructionStageChanged(int aiOldStage, int aiCurrentStage)`. Signatures come from the
Creation Kit wiki page "ObjectReference Script".

## Data

The record layout comes from xEdit `wbDefinitionsTES5.pas`
([shared field groups](../formats/records.md#shared-field-groups)):

| Field | Bytes | Meaning |
| --- | --- | --- |
| `DEST` | 8 | health (Int32), stage count, VATS targetable, unknown (UInt16) |
| `DSTD` | 20 | health percent, index, model damage stage, flags, self damage per second (Int32), explosion, debris, debris count (Int32) |
| `DSTF` | 0 | end of one stage |

Stage flags: 0x01 cap damage, 0x02 disable, 0x04 destroy, 0x08 ignore external damage.

## The stage rule

Damage adds up on the reference. A stage is reached when the health left falls to its
percent of the full health or lower:

```text
health - damage <= health * healthPercent / 100
```

Example: health 100, a stage at 50 percent and one at 0 percent. 60 damage reaches the 50
percent stage. 40 more reaches the 0 percent stage.

- A stage with the cap flag keeps health at its percent, so damage stops there.
- A stage with the destroy flag marks the object destroyed. Further damage does nothing.
- A stage with the disable flag disables the reference.
- `SetDestroyed(true)` jumps to the last stage. `SetDestroyed(false)` and `ClearDestruction`
  make the object whole again.

## In the game

Damage does nothing when the reference is disabled or deleted, when its model is not loaded, when
the damage is 0 or less, or when its health is already 0.

The health percent is the health left divided by the full health, times 100. The stages are checked
in their order in the record. A stage is reached when its health percent is at or above the new
health percent.

- A stage with the cap flag holds the health at its percent, so one hit cannot pass it.
- A next stage with the Ignore External Damage flag also holds the health at the current stage,
  unless the damage is forced, such as from a script.
- While the current stage has Ignore External Damage, damage that is not forced does nothing.

Example: full health 100, stages at 66 and 33 percent. A hit of 50 leaves 50 percent, so the
66 percent stage is reached. With the cap flag on that stage, the health stays at 66.

On a new stage:

1. The model changes. A stage with a `DMDL` model swaps to it. Otherwise the `NIF` switches to the
   stage's model damage stage.
2. A stage with self damage per second keeps damaging the reference each second while health is
   above 0.
3. For each stage passed, in order:
   - disable: the reference is disabled; a projectile is removed instead;
   - destroy: the reference is marked destroyed;
   - debris: the stage's debris count is the asked total, shared out by the `DEBR` percentages
     ([DEBR](../formats/explosions.md#debr)). The full total appears at each debris marker node of
     the model whose damage-stage window holds the new stage, and at the reference's position only
     when the model has none. The pieces' size follows the reference's scale;
   - explosion: the stage's explosion goes off once at each active [blast node](#blast-nodes) of the
     model. Without one it goes off once, near the middle of the reference. Its source is the
     reference, or for a projectile, the shooter and the weapon.
4. `OnDestructionStageChanged(old, new)` fires.

### Blast nodes

A blast node is a `BSBlastNode` block of the `NIF`. Only the block type counts, not the node's name.
A `BSDebrisNode` block marks a place for debris only.

- The game looks in the model that the reference had before the stage change. It does not use the
  nodes of the new `DMDL` model.
- The node stores a minimum and a maximum stage. It is active when the current model damage stage
  is from the minimum to the maximum, both included. The current stage is the model damage stage of
  the `DSTD` stage that the damage reached, not its place in the list. A model damage stage of 0
  keeps the value of the stage before it.
- Each active node gives its own full explosion, at the node's place and with its rotation in the
  world.

With no active node there is one explosion, with the rotation of the reference. It is at the centre
of the [bounding sphere](../rendering/actor-culling.md#bounding-spheres) of the old model, moved by
a random amount. With R as the radius of that sphere, x and y each move by -R to R, and z moves by
-R to 0.

Example: a barrel has one blast node with the limits 1 and 2. A stage with model damage stage 2 sets
its explosion off at that node. A stage with 3 sets it off near the middle of the barrel.

### Sources of damage

Damage comes from:

- a melee or hand-to-hand hit, the hit damage, not forced;
- a projectile that strikes a destructible reference that is not an actor, not forced: an
  arrow's or a bolt's damage, or for a spell projectile the
  [spell projectile damage](#spell-projectiles);
- an explosion, its damage times its falloff ([explosions](../combat/explosions.md#damage));
- a script, always forced;
- a [physics impact](#physics-impacts). It needs a rigid body, so a missile projectile in flight
  takes none.

An actor with `DEST` stages follows its Health instead of these amounts ([actors](#actors)).

### Spell projectiles

A spell needs no explosion to damage an object, but it needs a projectile that strikes it. A spell
without a projectile, such as one on the caster or a touch spell, never damages an object.

The total is a sum over the effects that are both hostile and detrimental. For each effect, $`m`$ is
the magnitude and $`w`$ the second value weight. $`h_1`$ is 1 when the first actor value is Health,
and $`h_2`$ is 1 when the second one is. Otherwise they are 0.

```math
\begin{aligned}
\mathrm{total} &= \sum (h_1 \cdot m + h_2 \cdot m \cdot w) \\
\mathrm{damage} &= \max(\text{own damage of the projectile},\ \mathrm{total})
\end{aligned}
```

Example: a spell has one such Health effect of magnitude 25 and one such effect of magnitude 10
whose second value is Health with weight 0.5. The total is $`25 + 10 \cdot 0.5 = 30`$. Its
projectile has damage 0, so the object takes 30.

- The magnitudes are those of the spell record. Dual casting, skill, and perks do not change them.
  An effect with the "no magnitude" flag counts as 0.
- An effect counts only when the conditions of its magic effect record (`MGEF`) pass. The subject is
  the struck object, and the target is the shooter, or nothing without one. The conditions that the
  spell itself puts on the effect are not tested. An effect with Health as both values tests its
  conditions once for each of the two.

  Example: an effect of magnitude 25 has the condition "the subject is an actor". On the magic
  effect record it gives a barrel 0 damage. On the spell's entry it gives 25.
- The projectile's own damage is that of the weapon that shot it. A pure spell has 0. An enchanted
  arrow uses the larger of the arrow's damage and its spell's total.
- A cone damages one object: the first on the line along its middle, when its front reaches the
  object. Other loose objects in the cone are only pushed.
- Each launch of a projectile damages an object once, with the full magnitude, not spread over time.

### Held flames

A held spell with a flame `PROJ`, such as Flames, launches again and again. Each launch uses the
flame that is already there and forgets what the flame has hit, so it can damage every object
again. Between launches no object is damaged. An actor in the flame loses health in every frame,
and the flame's impacts, model, and end are on the [flame spells](../magic/flame-spells.md) page.

- The first launch is in the first update after the cast starts. The next one follows after the
  relaunch interval, the float at offset 0x50 of the `PROJ` `DATA`: 0.175 s for Flames, 0.15 s for
  the Frostbite spray, and 0.1 s for a Skyrim dragon's fire.
- A timer drops by the frame time and goes back to the full interval at 0 or below. What it went
  below 0 is lost, and one update launches at most once.
- A launch casts 4 rays. Three stand evenly on a ring around the aim, turned by a random angle, and
  the fourth is the middle line. The angle between the ring and the aim is 0.9 times the largest
  declination variation of the particle emitters in the flame's model, or 0.05 radians when the
  model gives none. It is 0.0565 radians for Flames and 0.0785 for dragon fire.
- A ray is as long as the `PROJ` range, 768 units for Flames. For an actor it starts 64 units behind
  the launch point. It stops at its first valid hit, the nearest thing that
  [stops a ray](../magic/flame-spells.md#launches). An object that several rays hit counts once, so
  one launch damages at most 4 objects.

Example: Flames has one detrimental Health effect of magnitude 8. At 60 frames per second it
launches every 11 frames, 0.183 s. A barrel in the flame takes 8 damage each time, about 44 per
second.

### Physics impacts

When two bodies touch, the game tests both. Each object takes damage from the mass of the other
body, so a moving object that is destructible takes damage by the same rule. The object must have
`DEST` data and must not be destroyed yet. Neither side may be a projectile. The damage is not
forced.

| Mass of the other body | Class |
| --- | --- |
| Under 20 | 0 |
| 20 to under 50 | 1 |
| 50 to under 100 | 5 |
| 100 or more, or a body with no mass, such as a wall | 10 |

The speed is the closing speed along the contact normal, in metres per second of the physics engine
(game units / 69.99). At 500 or less there is no damage. Above it:

```math
\mathrm{damage} = (1 + 0.0001 \cdot \mathrm{speed}) \cdot \mathrm{class}
```

Example: a 60 kg body at 600 m/s gives $`(1 + 0.06) \cdot 5 = 5.3`$ damage. But 500 m/s is about
35,000 game units per second. No body moves that fast in play, so an impact does not break an
object. The rule for an actor uses the same number 500 in game units per second ([physics
damage](../physics/impulses.md#physics-damage)).

## Actors

An actor uses `DEST` only with at least one `DSTD` stage. Each health damage above 0, after the
difficulty multiplier, first lowers Health, then runs the stage check. The check ignores the
`DEST` health and the damage amount:

- The base is base Health, without modifiers, cut to a whole number.
- The old value is the destruction value stored by the last check, or base Health before the
  first one. The new value is current Health, at least 0.
- Old percent and new percent are each value over the base, times 100, rounded up. A new percent
  of 0 while Health is still above 0 counts as 1.
- A stage is reached when new percent ≤ stage percent < old percent. The stages are checked in
  record order.
- A reached stage with flag `0x01` (cap damage) stores stage percent × base / 100 and stops the
  check. A next stage with Ignore External Damage also stops it, unless the damage is forced.
  The cap never holds Health: only the stored value, which is the old value of the next check.

Example: base Health 100, a cap damage stage at 50% and a destroy stage at 0%. A hit of 30 leaves
70 Health and reaches nothing. A second hit of 30 leaves 40 Health: 40 ≤ 50 < 70, so the 50%
stage is reached, 50 is stored, and Health stays 40. The 0% stage is reached only at 0 Health.
Example: `dunSnaplegSpriggan` (stage at 10%) with base Health 200 reaches its stage at 20 Health,
not at 25 (12.5%, rounded up to 13).

## Projectiles

A live projectile whose `PROJ` declares a `DEST` stage is destructible from the moment its model
loads. Explosions and scripts damage it like any reference. A disable stage removes it. DLC2
spider spit has health 1 and one stage at 0% that destroys it and sets off an explosion, so any
explosion that deals it 1 or more makes it burst. `BoundArrowPROJ` also has `DEST` data. Whether
a weapon or another projectile can strike a projectile in flight depends on the collision
layers, which were not read.
