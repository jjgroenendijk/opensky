---
type: Subsystem
title: Papyrus destruction
description: How damage from a script moves a reference through the destruction stages of its
  base form, and where OpenSky differs from the game.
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

The state lives in the [script state](papyrus-script-state.md), so it is saved, and
the conditions `GetDestroyed` and `GetDestructionStage` read it.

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
   - explosion: the stage's explosion goes off at the centre of the reference's bounds, moved by a
     random amount within the bound radius. Its source is the reference, or for a projectile, the
     shooter and the weapon.
4. `OnDestructionStageChanged(old, new)` fires.

Damage comes from:

- a melee or hand-to-hand hit, the hit damage, not forced;
- a projectile that strikes a destructible reference that is not an actor, not forced: an
  arrow's or a bolt's damage, or for a spell projectile the larger of the projectile's damage and
  the spell's total health damage;
- an explosion, its damage times its falloff ([explosions](explosions.md#damage));
- a script, always forced;
- a physics impact, such as a thrown object. It needs a rigid body, so a missile projectile in
  flight takes none.

An actor with `DEST` stages follows its Health instead of these amounts ([actors](#actors)).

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

OpenSky damages a destructible live projectile with each explosion's damage times its falloff
at the projectile's position, as damage that is not forced, from the next update after the blast.
A stage that disables or destroys it removes it first; then each stage passed sets off its
explosion and throws its debris at the projectile's position.

Whether a spell without an explosion deals destruction damage was not found.

## Where OpenSky differs

- Spells without an explosion deal no destruction damage, and a projectile in flight takes
  damage only from explosions.
- A fast body damages a destructible object it touches, with the same damage it deals an actor
  ([impulses](impulses.md#physics-damage)). The body itself takes no destruction damage
  from the impact.
