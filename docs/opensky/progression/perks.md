---
type: Subsystem
title: Perks at runtime
description: Owning perks, the entry-point evaluator, condition tab subjects, the formulas that ask, and perk abilities in OpenSky.
tags: [engine, progression, perks, combat, magic, conditions, runtime-state]
---

# Perks at runtime

The game's perk rules are on [the Skyrim page](../../skyrim/progression/perks.md).

Ownership is a world state component. Evaluation is a pure calculation, and a runtime around it
gathers the owned effects and checks their conditions.

## Owning a perk

The perk component stores a sorted list of owned `PERK` identities, and nothing else. Every
change writes through the world state, so a new perk reaches the change log, the dirty counts,
and the save exactly like a learned spell ([runtime state](../saves/runtime-state.md)). The
component is removed when it becomes empty.

Two rules, as for the spellbook:

- Adding a perk this load order does not have is refused and counted. It could never be
  evaluated.
- A stored perk that stops resolving is kept. Removing a plugin must not destroy progress. The
  perk is only invisible to every query.

The seed
happens the first time something asks about that actor, not at cell build. A cell of townsfolk
who never fight would otherwise each write a component that only repeats their base record.

The player starts with no perks, because there is no `NPC_` record behind the player here.

Owned perks are saved in the `PRKS` chunk, one entry per actor with at least one perk. Only the
identities are written. The rank is derived from the chain, and the abilities are granted again
on load ([save chunks](../formats/save.md#chunks)).

## Ranks are chains, not numbers

So no rank number is stored. The rank is the position of the deepest owned record in the `NNAM`
chain: 0 when none is owned, 1 for the head alone. The deepest is used, not a count, because a
script can grant a later rank without the earlier ones.

The `PRKR` rank byte is not stored.

## The entry-point evaluator

The evaluator takes a value and a list of operands. Each operand is a function, its `EPFD`
payload, and its `PRKE` priority. It returns the new value, how many applied, and a reason for
each one that did not. It uses no store, no world, and no conditions.

The math is UESP's "Function Types" table. Add Range to Value draws a new number for each
evaluation, each value between its two ends equally likely, from the perk conditions' seeded
generator. It does not round the number. These functions are done:

| Id | Function | Done |
| --- | --- | --- |
| 01 | Set Value | yes |
| 02 | Add Value | yes |
| 03 | Multiply Value | yes |
| 04 | Add Range to Value | yes |
| 05 | Add Actor Value Mult | yes |
| 06 | Absolute | yes |
| 07 | Negative ABS Value | yes |
| 08 | Add Level List | no |
| 09 | Add Activate Choice | no |
| 0A | Select Spell | no |
| 0B | Select Text | no |
| 0C | Set AV Mult | yes |
| 0D | Multiply AV Mult | yes |
| 0E | Multiply 1 + AV Mult | yes |
| 0F | Set Text | no |

Anything a function cannot do leaves the value unchanged and is counted. This covers an
unsupported function, a missing or wrong payload, an actor value the caller cannot read, and a
result that is not finite. The rule for the whole system: an entry point nothing implements
never changes a number.

### Order

OpenSky applies operands from the highest priority
down. Ties keep the index order: priority, plugin, object ID, effect position. So one load order
always applies the same effects in the same order.

Order matters only when a `Set Value` meets another function. This order is a choice, not a
known fact.

## Which entry points are covered

Any entry point whose effects use one of the ten number functions can be evaluated. An unknown
entry point ID evaluates to no change. What differs is whether a rule asks. The
[perk entry points](perk-entry-points.md) page lists each rule that asks, and what it
binds.

## Condition tabs and their subjects

OpenSky copies that column
of UESP's "Perk Effect Types" table for all 92 entry points.

Another function that needs a placed
reference fails on a base form, and the effect does not apply.

A caller binds the subjects it knows. A tab whose subject is not bound is skipped and counted,
not failed. The effect then applies more widely than the record asks, and the counter shows how
often that happens. Failing the tab instead would turn off perks whose formula cannot name the
subject yet, which is a worse and silent error.

A bound tab is evaluated strictly by the normal [condition evaluator](../scripting/conditions.md). An
unimplemented function is false with a reason, and the effect does not apply.

### The live context

The tabs run in the same live condition context as dialogue and the crosshair. The context
also indexes every placed reference the evaluation binds, so a target condition such as
`IsUndead` or `GetIsRace` finds its reference. A formula can lay its own seam over the live
context for one question, such as the lock being picked for `GetLockLevel`, or the spell being
cast for `EPMagic_SpellHasSkill`.

A condition's FormIDs are written in the perk's own plugin. They are translated into the
load-order space the live stores use, one translation per plugin, built when the perk store
loads.

### Functions that pick something

Four functions pick something instead of computing a number: `Select Spell`, `Add Activate
Choice`, `Select Text`, and `Set Text`. A choice reader asks the runtime for the owned effects
that pass their conditions, highest priority first, and carries out what it gets. Each
entry point that uses one names its reader below.

So the header halving applies only when the named perk does not itself hook `Mod Spell Cost`. No
source says which one the game reads. This rule gives the observed cost either way, and still
works for a mod that sets only the header field.

## Abilities

A reconcile step makes the
effects from perks match the owned perks. Each granted spell's effects are applied as constant
[active effects](../magic/active-effects.md). Losing the perk removes exactly those.

It is a reconcile, not a hook on "add". Perks come from scripts, seeds, and loads, and a hook on
each path is one missed call away from an effect that never goes away.

Effects from perks are marked with a perk source. So the reconcile can tell a perk's ability
apart from the same spell the actor knows on its own. Removing by spell alone would remove an
effect the actor still has the perk for.

## Scripts and conditions

- A grant also updates abilities in the same call, so a
  perk from a script is saved like any other. A session with no perk data fails with a reason,
  instead of answering "no perks".
- The `HasPerk` condition is needed. It reads live ownership on every evaluation.

- A `HasPerk` that names a perk no loaded plugin defines is counted as unavailable. It does not
  mean "this actor does not have it". The record must exist, not only resolve, like the keyword
  rule.

## Not part of this system

- Spending perk points and tree requirements belong to
  [character leveling](character-leveling.md).
- Skill experience: [skill advancement](skill-advancement.md).
