---
type: Game Behaviour
title: Character leveling
description: The level curve and its settings, what an attribute pick does, when the level changes, and the perk tree facts a perk point spend relies on.
tags: [engine, progression, leveling, perks, actor-values, conditions, papyrus]
---

# Character leveling

Skills rise by use ([skill advancement](skill-advancement.md)). Each skill point adds
character experience. Enough experience raises the character level, which gives one attribute
pick and one perk point. This page covers that second half.

The record side is [perks](../formats/perks.md) for `PERK`, and
[actor value information](../formats/actor-value-information.md) for the `AVIF` perk tree that
every spend is checked against.

## The curve

From UESP [Skyrim:Leveling](https://en.uesp.net/wiki/Skyrim:Leveling):

| Question | Formula |
| --- | --- |
| What does the next level cost? | `fXPLevelUpBase + level * fXPLevelUpMult` |
| What has a character earned in total by level N? | The sum of every cost below N |

The wiki also gives the curve with the vanilla numbers filled in: `(Current level + 3) * 25` for
one level, `12.5 * N^2 + 62.5 * N - 75` for the total, and the inverse
`FLOOR(-2.5 + SQRT(8 * XP + 1225) / 10)`. These are the setting formulas with 75 and 25.

The wiki states two end points: 100 experience to leave level 1, and 1300 to leave level 49.

Leftover experience carries over, and one award can cross several levels. The wiki:
"Over-training will still grant you level ups even if the progress bar is stuck at 100%".

## Settings

Values of the settings on the install:

| Setting | Value | Meaning |
| --- | --- | --- |
| `fXPLevelUpBase` | 75 | The fixed part of the level cost |
| `fXPLevelUpMult` | 25 | What each level already held adds to the cost |
| `iAVDhmsLevelUp` | 10 | Points one attribute pick adds |
| `fLevelUpCarryWeightMod` | 5 | Carry weight a stamina pick adds |

`Skyrim.esm` sets all four.

[Actor values](actor-values.md) also reads `iAVDhmsLevelUp`, as the points an NPC's
class spreads over the three attributes.

## When the level changes

Vanilla banks levels and changes the number only when the player opens the skills menu: "when
you do choose to level, you will be raised to the highest level earned through skill
progression". `Actor.GetLevel` follows the menu: "if you have leveled up but have yet to go into
the perk menu screen, this will still return your level seen in the HUD"
([GetLevel - Actor](https://www.creationkit.com/index.php?title=GetLevel_-_Actor)).

An award only banks experience. Opening the skills menu gives **one** level and its perk point, and
opens the choice of health, magicka, or stamina. After the choice, the next waiting level is given
and the choice opens again. So the menu shows "if you gained 4 levels you will be prompted to make 4
choices in succession". Until a level is given, `GetLevel`, `PC Level Mult` scaling, and every
condition read the old level.

No screen opens by itself when the experience is enough for the next level. Only the HUD notice
`sLevelUpAvailable` ("Level up available.") shows. While a level waits, it shows again, at most once
every 5 minutes, not once per level. In beast form the level is not given, unless a special state of
the player allows it.

The 5 minutes are real time. They also run in menus, and stop only while the game window is not
active. The HUD looks for a waiting level when they are over, and then starts them again, also when
no level waits. A notice that a skill went up starts them again too.

Example: a level 5 player has experience for level 7. Opening the skills menu gives level 6 and its
choice, and then level 7 and its choice.

## The attribute pick

One pick uses one owed choice and does three things, in this order:

1. It adds `iAVDhmsLevelUp` points to the chosen value.
2. For stamina only, it adds `fLevelUpCarryWeightMod` to carry weight. UESP makes this a rule of
   the pick, not of stamina: "Adding to your base stamina when you level up increases your carry
   weight by 5. ... Temporary changes to your stamina (such as damage, drain, or fortify) do not
   affect your carry weight" ([Skyrim:Stamina](https://en.uesp.net/wiki/Skyrim:Stamina)).
3. It fills health, magicka, and stamina: "When you accept the new level ... your character is
   fully healed, regaining any Health, Magicka, and Stamina that was depleted."

## Spending a perk point

A node's `CNAM` array is "Line to Index". It points from parent to child. So a box's parents are
the boxes whose lines reach it. `AVOneHanded` on the local install, from
`make run-cli ARGS="record show AVOneHanded"`:

```text
#0  perk NULL,           lines to [7]
#7  perk Armsman00,      lines to [4, 3, 5, 1, 6]
#1  perk FightingStance, lines to [2, 11]
```

The entry node has no perk. So the first real box of every tree has a parent that costs nothing.
A higher rank is not its own box: `Armsman20` to `Armsman80` are not in the tree. The box of a
rank is found by following `NNAM` back to the start of the chain.

Vanilla writes the parent both as a `HasPerk` condition and as a tree line. `Armsman00` has
no conditions. `Armsman20` has both `GetBaseActorValue One-Handed >= 20` and
`HasPerk Armsman00 == 1`.

## Conditions

Indices are the stored numbers. The Creation Kit adds 4096.

| Index | Function | Returns |
| --- | --- | --- |
| 80 | `GetLevel` | The actor's level: derived for an NPC, the character level for the player |
| 277 | `GetBaseActorValue` | The base value, never with modifiers |

`GetBaseActorValue` reads the base on purpose. A fortified skill is not a trained one, so a
potion cannot buy a perk requirement ([condition evaluation](../scripting/conditions.md)).

## Papyrus

| Native | Source | Effect |
| --- | --- | --- |
| `Actor.GetLevel()` | Vanilla | The actor's level, through the same baseline as every actor value |
| `Game.GetPerkPoints()` | SKSE | The player's unspent perk points |
| `Game.ModPerkPoints(int)` | SKSE | Adds or removes points, clamped to 0 to 255 |
| `Game.AddPerkPoints(int)` | Vanilla | Adds points with the same clamp; "Negative values are ignored" |
| `Game.SetPerkPoints(int)` | SKSE | Sets the pool; a negative value gives 255 |

`GetPerkPoints` and `ModPerkPoints` are not vanilla Papyrus. The Creation Kit wiki lists them as
SKSE additions to the `Game` script ([Papyrus VM](../scripting/papyrus-vm.md)). The negative-value
rules come from [AddPerkPoints - Game](https://ck.uesp.net/wiki/AddPerkPoints_-_Game) and
[SetPerkPoints - Game](https://ck.uesp.net/wiki/SetPerkPoints_-_Game).
