---
type: Game Behaviour
title: Perks at runtime
description: Ranks as record chains, the function types, condition tab subjects, the formulas that ask, activate choices, and perk abilities.
tags: [engine, progression, perks, combat, magic, conditions, runtime-state]
---

# Perks at runtime

The record side is on the [perks](../formats/perks.md) page: what a `PERK` is, how its effect
sections decode, and how entry points are indexed across the load order. This page covers who
owns a perk, and what an owned perk does to a number.

An NPC gets the perks of its own `PRKR` list. The list comes through the template chain when
the `ACBS` "Use Spell List" flag is set. UESP names that bit "Use spelllist (both spells and
perks)", so an actor that takes its spells from a template takes its perks from it too.

## Ranks are chains, not numbers

Each rank of a vanilla perk is its own `PERK` record, joined by `NNAM`. The game adds the record
for the rank it wants. Example: taking the second rank of Armsman adds `Armsman20`. Then
`Armsman00` turns itself off, because its perk owner condition is `HasPerk Armsman20 == 0`.
This was read from the local install.

UESP marks the `PRKR` rank byte "uint8 Rank (no longer in use)".

## The entry-point evaluator

The math is UESP's "Function Types" table:

| Id | Function | New value |
| --- | --- | --- |
| 01 | Set Value | `VALUE` |
| 02 | Add Value | `Value + AMOUNT` |
| 03 | Multiply Value | `Value * FACTOR` |
| 04 | Add Range to Value | `Value + random(MIN, MAX)` |
| 05 | Add Actor Value Mult | `Value + AV * FACTOR` |
| 06 | Absolute | `Abs(Value)` |
| 07 | Negative ABS Value | `-Abs(Value)` |
| 08 | Add Level List | a list |
| 09 | Add Activate Choice | a button |
| 0A | Select Spell | a spell |
| 0B | Select Text | a text |
| 0C | Set AV Mult | `AV * FACTOR` |
| 0D | Multiply AV Mult | `Value * AV * FACTOR` |
| 0E | Multiply 1 + AV Mult | `Value * (1 + AV * FACTOR)` |
| 0F | Set Text | a text |

`Add Range to Value` adds one random number between `MIN` and `MAX`. The distribution is uniform,
and the number is not rounded. A new number is drawn at each evaluation. It comes from one random
generator that many parts of the game share, seeded once from the clock. So a result cannot be
repeated from a save or a record.

### Order

The `PRKE` priority byte is the only order a record gives. UESP says: "Priority - Assumed to be
how to order/iterate through perk sections".

## Condition tabs and their subjects

An entry-point effect has one to three `PRKC` condition tabs. The `PRKC` byte is an index into the
entry point's own list of condition subjects, not a run-on type. For `Mod Attack Damage` the list is
(Perk Owner, Weapon, Target), so tab 1 asks about the weapon. For `Allow Mount Actor` it is
(Perk Owner, Target): `DLC2TameDragonActivatePerk` asks on tab 1 whether the dragon has the keyword
`DLC2DragonMountKeyword`, which the quest `DLC2TameDragon` gives to the dragon the player tamed.

A subject is one of two kinds:

- A placed reference: the perk owner, the target, the attacker, or the locked reference.
- A base form: the weapon, the item, the spell, or the enchantment. There is no placed
  reference behind a swung sword or a cast spell, so the condition runs on the record itself.

`HasKeyword`, `GetIsID`, and `IsInList` answer on a base form. Example: `Armsman00`'s weapon tab
asks `HasKeyword WeapTypeSword` (and the other one-handed types), so the perk raises one-handed
damage only. A spell or an enchantment has no `KWDA`, so `HasKeyword` reads the keywords of its
effects, the same rule `EPMagic_SpellHasKeyword` uses.

When the action has no such object, a tab with conditions fails and the effect does nothing. A tab
without conditions still passes. Example: a [bash](../combat/melee-damage.md#power-attacks-and-bashes)
has no weapon to test, so `Armsman00` does not raise its damage.

## Where perks change numbers

Each formula multiplies the perk term in the same place as the fortify term. This follows the
shape on UESP "Skyrim:Weapons":
`... * (1 + perk effects) * (1 + item effects) * (1 + potion effect)`.

- Melee and archery: the strike terms, beside the fortify bonus
  ([melee damage](../combat/melee-damage.md)).
- Blocking: the block fortify bonus times the `Mod Percent Blocked` result. A blow from an NPC and
  a blow from the player use the same code.
- Spell cost: the `SPIT` half-cost perk, if the caster owns it, then `Mod Spell Cost` on what is
  left ([magic](../magic/active-effects.md)).

### One discount, written twice

On the local install, `Flames` costs 24 and names `DestructionNovice00` as its half-cost perk.
That perk's only effect is `Mod Spell Cost` x 0.5. So the header field and the entry point are
the same discount. Applying both would charge 6, where the game charges 12.

## Activate choices

The `Activate` entry point (14) lets a perk add a choice to the use key. Each passing effect
with the `Add Activate Choice` function is one choice. Its condition tabs run on the perk owner
and on the target (UESP "Skyrim Mod:Mod File Format/PERK"). Vanilla uses it for vampire and
werewolf feeding, Namira's ring, and the Harvest Blood quest.

`EPF3` holds two flags and a fragment index ([perks](../formats/perks.md)):

- "Run immediately": the choice runs on the press, with no menu.
- "Replace default": the target's own action does not run.

One press works like this:

1. Every run-now choice runs.
2. No other choice: the target's own action runs, unless a choice replaced it.
3. One other choice, and a choice replaced the action: that choice runs with no menu. The
   prompt still shows the target's verb: these choices are worked out only on the press
   ([HUD](../world/interaction.md#hud)).
4. Otherwise a message box asks `sActivationChoiceMessage` ("What would you like to do?") and
   lists the choices by their `EPF2` label, then the target's verb, unless a choice replaced
   it.

On the local install, `VampireFeed` has two choices with no flags, so a sleeping target gets a
menu with "Feed" and the normal action. `PlayerWerewolfFeed` has both flags set and names a
spell, so it runs at once and the normal action does not. The CK wiki says only the player runs
these choices ("Perk Fragments", <https://ck.uesp.net/wiki/Perk_Fragments>), so only the
player's perks are asked.

A choice runs the fragment that its index names in the perk's `VMAD` fragment table
([VMAD](../formats/vmad.md)), as `Fragment_N(ObjectReference akTargetRef, Actor akActor)`. The
compiled `PRKF_VampireFeedBeds_000CF02C` script lists `akTargetRef` before `akActor`, which
agrees with that order. A choice that names a spell (`EPFT` 4) also casts it on the target, with
the player as the caster.

## Abilities

An ability perk effect grants a `SPEL` while the perk is owned. A function that selects a spell is
not an ability. That spell lands when the entry point fires, for example on a hit, and is not
carried.

- `Actor.AddPerk`, `Actor.RemovePerk`, and `Actor.HasPerk` are native functions
  ([Papyrus VM](../scripting/papyrus-vm.md)).
- The `HasPerk` condition is stored index 448, Creation Kit 4544, with parameter 1 `ptPerk`. It is
  how a rank chain turns itself off.

## Not part of this system

`AddPerk` grants without cost, as the Creation Kit says. Quests, scripts, and races hand
out perks that no tree gates. The perk tree layout comes from `AVIF`
([actor value information](../formats/actor-value-information.md)), not from `PERK`.
