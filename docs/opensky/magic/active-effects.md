---
type: Subsystem
title: Magic and active effects
description: How OpenSky applies, stores, ticks, suspends, stacks, tapers, and saves a timed magic
  effect.
tags: [engine, magic, effects, actors, alchemy]
---

# Magic and active effects

The game's rules are on [the Skyrim page](../../skyrim/magic/active-effects.md). This page covers
how OpenSky applies, stores, ticks, and saves an effect once it is applied.

## The two timed behaviors

Each effect records how much of the slot it owns, so two overlapping buffs each give back exactly
what they put in. An effect with the Recover flag clear pays the magnitude times the step's seconds
in each step.

The simulation step is 1/60 s, which has no exact binary value, so sixty steps add up to slightly
less than one second. An effect snaps to its duration once less than half a step remains. Without
that, it would take one extra step to end, and pay for it.

## Held casts

The hits of one held cast carry a `HeldCast`: the hand, and what ends the effect (its time, the
cast, or the cast within the spell's area). `ActiveEffectRuntime` renews the effect that the same
hand already holds and starts no second one. An effect that its cast ends asks the caster in each
step whether that cast still runs.

An `ApplicationTally` counts, for each application, what started, what was renewed, and what stayed
hidden. From it the coordinator knows whose hit look and sound to show, as
[the game does](../../skyrim/magic/held-spells.md#what-each-hit-sends).

## Which archetypes run

An archetype with no rule applies nothing and adds to a count per archetype, so the missing work is
measured. A record that names no actor value in the vanilla table has its own count.

| Archetype | What OpenSky does |
| --- | --- |
| Value Modifier (0) | Moves the `MGEF` primary actor value by the `EFIT` magnitude |
| Dual Value Modifier (5) | Moves two values, the second scaled by the second AV weight |
| Peak Value Modifier (34) | Moves one value, and keeps the keyword the stacking rule compares |

## The expiry floor

UESP states this for health only. OpenSky applies it to magicka and stamina too, because they share
the storage and the release path, and a timer that leaves a living actor at zero magicka would be
the same invented loss.

## The component

An actor's effects are a world state component, in the order they were applied
([runtime state](../saves/runtime-state.md)). It is separate from the actor value component because
the two change at different rates: current health is written sixty times a second, and the effect
list only when something is applied, ends, or is dispelled.

Each effect holds its source (potion, ingredient, spell, or enchantment, with the record key), the
`MGEF`, the caster if there is one, its mode, its duration and elapsed time, and one entry per actor
value it moves. Effects are numbered per actor, not globally, so two doses of the same potion are
two effects, and the numbers survive a save with no counter in the save. The component is removed
once it is empty.

## Ticking

Effects advance in whole 1/60 s steps, at most eight per frame, on the same world update as
regeneration and the Papyrus VM. A paused frame gives zero time, so nothing advances in a menu. The
player and actors in loaded cells tick. An actor in an unloaded cell is not simulated.

Regeneration rewrites the whole actor value component every frame. It keeps the override table
through that write. Without that, a held modifier would last exactly one frame.

## Conditions

A list OpenSky cannot evaluate is a false with a reason, and the entry is skipped and counted, never
passed quietly.

The suspended flag is saved, because a sleeping effect has no script and must get none from a load.

## Stacking

Peak Value Modifiers with one keyword and the same actor values form a group. `settlePeaks` gives the
value to the largest one, and to the newer of two equal ones. The others stay on the actor with no
part of the value, and their time runs on. When the largest ends, the next one acts. For example,
Oakflesh (40) waits under Ironflesh (80) and gives its 40 again when Ironflesh ends first. The same
spell by the same caster replaces its older cast.

## Tapering

OpenSky applies it to an effect that pays in each step (Recover clear). A step in the taper pays the
mean share over its own time, so the whole taper pays UESP's total at any step length.
For example, a 5 second Damage Health of 10 with weight 0.5, curve 1, and taper duration 4 pays
10 a second for five seconds, and then 4.375, 3.125, 1.875, and 0.625 over the next four: 10 in all,
as $`10 \times 0.5 \times 4 / 2`$ gives. An effect with no duration also moves the value
when it lands, so Firebolt's hit takes 25 at once, and its burn starts from there.

## Hit notices

OpenSky counts an entry as refused when a target check stops it, such as the level cap or Turn
Undead on the living. Each entry a level cap refuses shows its own "too powerful" line. The
"resisted" line shows once, when the target refused every entry tried on it. An entry OpenSky does
not carry out yet counts as tried, because the game would apply it.

## Potions and ingredients

The unit is removed through the inventory, and only on success. A consume that applies nothing
because the effect is not implemented still uses the unit.

## Saving

Timed effects go in the `AEFF` chunk ([save chunks](../formats/save-actor-chunks.md)). It
stores elapsed time, not remaining time, so a loaded effect shows the same total duration as before.

The `AVOV` chunk leaves out the temporary slot, because saving both it and the effect behind it
would double every buff. Each saved effect records how much of the slot it owns, and the slot is
rebuilt from that after a load. Instant effects are not saved: they already moved a value, and the
value is saved.

The player's slot is rebuilt as soon as the state loads. At that time the cells have not streamed
back in, so no other actor has a holder yet. Each NPC that had effects is kept in a list, and its
slot is rebuilt on the first frame its holder is loaded again.
