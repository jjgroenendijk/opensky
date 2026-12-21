---
type: Subsystem
title: Character leveling
description: Where level, experience, and perk points are saved, how an attribute pick is stored, the live player level, and the rules for spending a perk point.
tags: [engine, progression, leveling, perks, actor-values, conditions, papyrus]
---

# Character leveling

The game's rules are on [the Skyrim page](../../skyrim/progression/character-leveling.md).

## The curve

OpenSky
computes from the settings, and the tests check the result against the closed forms up to
level 60. So a load order that changes the settings moves the whole curve.

## Settings

Read from the local install with `make run-cli ARGS="gmst list fxp"` and the matching
prefixes. The fallback values agree with `Skyrim.esm`. They are still read, not assumed.

## Where progress is saved

A player progress component holds the level, the experience toward the next level, the unspent
perk points, the owed attribute picks, the picks already made, and a count of skill points
gained. It is saved in the `PLVL` chunk. How often each skill was made legendary rides in a
`PLGD` chunk beside it. A session that never leveled writes no chunk
([save chunks](../formats/save.md#chunks)).

Skill progress is not here. It lives in the `Skill Advance` actor values, because the vanilla
table already has one slot per skill for exactly that. Nothing in that table holds a character
level, so the level needed its own component.

The effect of an attribute pick is not here either. The ten points are a base offset on the
chosen actor value, saved in `AVOV`. Two homes for the same points could disagree. The list of
picks only records what happened.

## When the level changes

The skills menu asks for one level when it opens and for the next one after each attribute pick.
A pick that is still owed holds the next level back, and so does beast form. Experience for the
levels that wait stays banked, so it is in the save.

## The attribute pick

The pick adds its points to the chosen value's base offset. So it adds on top of the
record values and survives when the value is derived again.

A pick with none owed is refused.

## The live player level

The actor value resolvers are built once per load order. They need the player's level, because
an NPC with `PC Level Mult` scales from it. Storing the level on them would mean rebuilding them
at each level-up. So they share one small level source. Leveling writes into it, and every derived
value uses the new level on its next read. With no progression, the level is 1.

Conditions and Papyrus read the level through the same derived baseline as every other actor
value.

## Spending a perk point

One validator enforces the tree, the rank order, and the skill requirement. The perk runtime
stays a plain grant layer, because quests, scripts, and races also give perks that no tree
limits ([perks](perks.md)).

| Rule | Refusal | Source |
| --- | --- | --- |
| The record resolves | `unresolvedPerk` | A perk that does not resolve could never be evaluated |
| The perk is playable | `notPlayable` | `PERK` `DATA`. A quest perk is not bought with a point |
| Not owned yet | `alreadyOwned` | A second purchase buys nothing |
| In a tree | `notInPerkTree` | The `AVIF` perk tree nodes |
| Rank order | `previousRankMissing` | The record whose `NNAM` names this one must be owned |
| Tree parent | `parentMissing` | A box that `FNAM` marks as needing a parent needs an owned parent |
| Record conditions | `unmetCondition` | The perk's own `CTDA` list, which holds the skill requirement |

The rank, parent, and condition rules overlap on vanilla data, on purpose. Checking only one rule
would let a tree written another way be climbed out of order.

## Papyrus

A session with no leveling
refuses all of them, instead of answering 0, which would look like a player who spent everything.

## Menus, legendary skills, and the altar

The [skills menu](../ui/skills-menu.md) spends the pick and the points, and covers legendary
skills and the Dragonborn altar. Experience multipliers are a perk entry point
([skill advancement](skill-advancement.md#experience-multipliers)).
