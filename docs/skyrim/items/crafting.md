---
type: Game Behaviour
title: Crafting
description: Which recipes a crafting station offers, how a recipe is checked, what a craft gives, how tempering raises quality, and the messages for a refused craft.
tags: [game, crafting, inventory, conditions]
---

# Crafting

A crafting station is a `FURN` base with workbench data (`WBDT`). Using it opens a crafting
session. The record layouts are on [recipes](../formats/recipes.md) and
[world records](../formats/world-records.md).

## Which recipes a station offers

A recipe's `BNAM` names a keyword. A station offers every recipe whose keyword is in the
station's `KWDA`. The bench type does not decide this. A station whose keywords name no recipe,
opens a session with no recipes. An alchemy lab (bench type alchemy or alchemy experiment)
brews from ingredients instead ([alchemy](alchemy.md)). Enchanting uses its own system,
not `COBJ`.

## The verdict

The conditions decide whether the recipe is listed at all. The CK wiki calls them "Match
Conditions", the "pre-requisites for the recipe to appear in the crafting menu" ([Constructible
Object](https://ck.uesp.net/wiki/Constructible_Object)). So the crafting menu hides a recipe whose
conditions fail. Missing components only mark the row as not makeable.

## What a craft writes

After the write, one skill use is reported for the station's `WBDT` skill. UESP
"Skyrim:Leveling" gives the amount as `count * (25 + 3 * value^0.65)`, where `value` is the
base value of one made item. The three numbers are the settings `fConstructibleSkillUseConst`,
`fConstructibleSkillUseMult`, and `fConstructibleSkilluseExp`. The `AVIF` skill-use
multiplier and offset then turn the amount into experience
([skill advancement](../progression/skill-advancement.md)). A bench with no skill reports nothing.

## Tempering

A sharpening wheel or an armor table (bench types smithing weapon and smithing armor) improves
an item instead of making one. Its recipes look like crafting recipes, but the created object
is the item to improve. Checked on the install: `TemperArmorIronCuirass` creates the iron
cuirass from one iron ingot, with the conditions `EPTemperingItemIsEnchanted != 1` OR
`HasPerk == 1` (Arcane Blacksmith).

A temper uses up the parts and keeps the item count. `EPTemperingItemIsEnchanted` reads whether that
item's record has an enchantment.

The formulas come from UESP "Skyrim:Smithing":

| what | formula |
| --- | --- |
| best quality level | `floor((effective skill + 38) * 3 / 103)` |
| effective skill | `(skill - 13.29) * (1 + perk) + 13.29`; `1 + perk` is the Mod Tempering Health value |
| damage or rating bonus | `(3.6 * level - 1.6) * factor`; factor 1 for body armor, else 0.5 |

Levels 1 to 6 are Fine, Superior, Exquisite, Flawless, Epic, and Legendary. Skill 15 reaches
Fine and skill 100 reaches Flawless. The names come from the string settings
`sHealthDataPrefixWeap1` to `6` for weapons and `sHealthDataPrefixArmo1` to `6` for armour. A level
past the sixth reads as the sixth name with the extra levels, such as `Legendary +1`.

## Refused crafts

A craft that fails shows a string setting on the HUD:

| case | setting |
| --- | --- |
| a forge recipe without its components | `sLackRequiredToCreate` |
| a temper whose `EPTemperingItemIsEnchanted` condition fails | `sLackRequiredPerkToImproveMagical` |
| a temper whose other condition fails, such as a material perk | `sLackRequiredPerksToImprove` |
| a temper without its components | `sLackRequiredToImprove` |
| a copy already at the best quality the skill reaches | `sLackRequiredSkillToImprove` |
