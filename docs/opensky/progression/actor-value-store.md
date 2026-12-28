---
type: Subsystem
title: Actor value store
description: "How OpenSky stores runtime actor values: the current values, the override table, base writes as deltas, regeneration, HUD bars, and saving."
tags: [engine, actors, gameplay, stats, runtime-state, hud, papyrus]
---

# Actor value store

The game's rules for the writes, regeneration, and stamina use are on [the Skyrim
page](../../skyrim/progression/actor-value-store.md).

The baselines come from records ([actor values](actor-values.md)). This page covers what a session
does to them. The store is a world state component ([runtime state](../saves/runtime-state.md)).

## Current values

The component stores the current health, magicka, and stamina, and not their maximums. A maximum is
a pure function of the `RACE`, `CLAS`, and `NPC_` records. Storing it would let a save keep a number
a changed load order no longer gives. So maximums are derived again, never saved, like the inventory
and quest baselines.

Every stored value is finite and not negative. The component's initializer enforces it, so the
runtime, the HUD, and the save can each rely on it, and the save decoder can pass broken floats
straight in.

Zero health is derived, not stored. A stored flag and a stored health could disagree, and after a
save round trip nothing would say which is right.

Nothing in the runtime throws. A negative or NaN damage amount is ignored, an unknown actor falls
back to a baseline, and every write is clamped. This is runtime state, not file parsing: an actor
that cannot be hit because a write threw is worse than one that takes a clamped hit. A refused write
writes nothing at all. Otherwise a zero-damage call would write the baseline back and mark a clean
reference as changed.

The player's baseline comes from the race chosen in the race menu, else a configured race, else the
`Player` record's race. With no resolved race, the fallback is also 100/100/100.

## The override table

Besides the three current values, the component holds a sparse table keyed by vanilla table index.
An actor has 164 values, and a session touches a few. A dense table would save a number for every
value a record gives. An index missing from the table reads its baseline. An override that returns
to nothing is removed, not kept at zero: an actor whose fire resistance went up and back down is an
actor nothing happened to.

Each entry is a base offset plus three modifier slots.

| Slot | Written by | Saved |
| --- | --- | --- |
| Base offset | `SetActorValue`, a skill advance, an attribute pick | Yes |
| Permanent | `ModActorValue` and `ForceActorValue` | Yes |
| Temporary | An active magic effect | No. The effect sets it again on load |
| Damage | `DamageActorValue`. Never positive | Yes |

The eighteen `Skill Advance` slots (indices 114 to 131) hold skill experience, one per skill in the
same order ([skill advancement](skill-advancement.md)).

Callers read a resolved entry: an absolute base plus the three modifiers. The store builds it from
the baseline on the way out and takes it apart on the way in, so nothing outside the component knows
that a stored base is a distance.

The current value of any other value is derived, never stored, for the same reason as zero health.
Damage moves the damage slot and stops the current value at zero. Restore moves it back toward zero
and stops there, so a restore can never lift a value above its base and modifiers.

A primary (health, magicka, stamina) is the one kind whose current value is stored. The HUD, the
save, combat damage, and the death check all read it. The table adds the ceiling above it:

```text
base(primary)    = derived maximum + base offset
maximum(primary) = base + permanent + temporary
current(primary) = the stored number, clamped to 0 ... maximum
```

So the damage slot is never written for a primary: its damage is already the gap between current and
maximum. A write that moves a primary's maximum moves the current value by the same amount.

That is documented on the Skyrim page. Damage already taken is kept: an actor at 90/100
modified by -10 reads 80/90.
A timed Fortify Health, Magicka, or Stamina effect writes the temporary slot, so the bar's ceiling
rises and falls with it. At expiry a living actor is left at 1, not 0, when the lost ceiling would
empty the value ([active effects](../magic/active-effects.md)).

## A base write is a delta

A base override is added to the baseline derived again from records. It never replaces it. The
records say what a value is. The store says only what the session did to it. The two are added on
every read. This one rule decides every case:

- A level change, a race change, or a new load order derives the baseline again, and every value
  moves with it. Nothing keeps a number a plugin no longer gives.
- A trained or script-set value is never overwritten by that, because it was stored as a distance.
- A trained value still gains from a level-up, because the derived part moved under it. A skill
  trained by five points stays five points above whatever the records now give.
- An override of zero is not stored, so an actor that ended where it started is clean in the save.

Storing an absolute base was rejected. It keeps a trained skill safe, but freezes it: a level-up
would raise the derived skill under a fixed number and change nothing, and a load order that
rebalanced a race would be invisible to every actor the session touched.

The skill advance call checks that the index is one of the eighteen skills. A skill advance that
lands on `Aggression` because of an off-by-one index is a bug, and it fails loudly at the one call
that only ever means a skill.

## Writing from Papyrus

OpenSky answers 0/0 and then 25/25 for the `ForceActorValue` example on the Skyrim page.
A negative argument passes through as negative. That is the opposite of `DamageActorValue`, and it
is on purpose: the wiki's own `ModActorValue` example uses -10. Health that reaches zero through any
of the three is a death on the same call, like a fatal blow. So a script that forces health to zero
and then asks `IsDead()` does not see a living actor on the floor. `SetAV`, `ModAV`, and `ForceAV`
are Papyrus wrappers and need no registration.

## Regeneration

The gain per second and the pauses follow the rules of the game
([regeneration](../../skyrim/progression/actor-value-store.md#regeneration)). Regeneration runs on a
1/60 s fixed step, like the Papyrus VM, on the same world update. A paused frame gives zero time,
and zero time does nothing, so menu pause needs no extra code. Negative or non-finite time is
treated the same way. A long stall runs at most eight steps. Actors are updated in sorted order, so
the result does not depend on how they were collected.

Health does not regenerate at zero. An actor at zero is dead or bleeding out, and that is for
[death](../physics/ragdoll.md) to decide. Only the player and actors in loaded cells regenerate. An
actor in an unloaded cell is not simulated.

The base of a rate value is the race's percentage, so a script that reads `HealRate` gets it. The
player's `CombatHealthRegenMult` of 0.7 comes from the ability `PCHealRateCombat` on the `Player`
record, not from a constant.

A Fortify effect of a spell raises the player's maximum but does not count for the gain. The world
adapter sums those effects from the active effects of the player.

The damage pause is not saved.
Each step rewrites the whole component and keeps the override table, so a buff survives. Refill
fills to the effective maximum and keeps the table. "Reset to records" drops it.

## Stamina use

`StaminaSettings` reads the costs from the install.

## HUD bars

The engine turns current values and maximums into HUD meter values and only sends them on a change,
so a still HUD is not drawn again every frame. This lives in the engine, not the AppKit controller,
so a test can damage the player and watch the meters with no window. An actor with a zero maximum
shows an empty bar, never a full one.

## Saving

Current values go in the `AVAL` chunk, one entry per actor that differs from a full baseline. The
override table goes in `AVOV`, and each `AVOV` entry travels beside that actor's `AVAL` entry. The
temporary slot is not saved: the active effect sets it again on load, and saving both would double
the buff. The layouts, and why these are separate chunks, are on the
[save chunks](../formats/save-actor-chunks.md) page.

Maximums are not saved. So a save loaded against changed records gets the new numbers. The stored
current value is kept, and the first change clamps it into the new range.
