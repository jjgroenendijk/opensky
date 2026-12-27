---
type: Game Behaviour
title: Perk entry points
description: Which formula reads each perk entry point and what it binds.
tags: [engine, perks, combat, magic, barter, stealth, crafting]
---

# Perk entry points

A perk entry point is a named place in a game rule where perks may change a value. The
[perks](perks.md) page explains how one is evaluated. This page lists which rule reads
each one. An entry point that no rule reads changes nothing.

Sources: the Creation Kit wiki page "Perk Entry Point"
(<https://ck.uesp.net/wiki/Perk_Entry_Point>), and UESP "Skyrim Mod:Mod File Format/PERK" for the
condition subjects. The numbers are xEdit's.

## Weapon hits

Every weapon hit, by the player or an NPC, melee or arrow, builds one set of strike terms. The
attacker owns the attack perks, with the weapon and the target bound. The struck actor owns the
defence perks, with the attacker and its weapon bound.

| Entry point | Id | Where |
| --- | --- | --- |
| Calculate Weapon Damage | 0 | the running damage, such as Silver vs undead |
| Calculate My Critical Hit Chance | 1 | the critical chance, in percent |
| Calculate My Critical Hit Damage | 2 | the critical damage |
| Mod Enemy Critical Hit Chance | 17 | the critical chance of a hit on the perk's owner |
| Mod Sneak Attack Mult | 18 | the sneak-attack factor |
| Mod Bashing Damage | 26 | a bash |
| Mod Power Attack Stamina | 27 | the stamina a player power attack costs |
| Mod Power Attack Damage | 28 | a power attack |
| Mod Incoming Stagger | 33 | the struck actor's stagger |
| Mod Target Stagger | 34 | the stagger the attacker causes |
| Mod Attack Damage | 35 | every swing and arrow |
| Mod Incoming Damage | 36 | the struck actor's damage |
| Mod Target Damage Resistance | 37 | the struck actor's armour rating |
| Mod Shield Deflect Arrow Chance | 40 | an arrow that strikes an actor with a shield |
| Set Sweep Attack | 50 | whether a swing strikes every actor in its arc |
| Apply Combat Hit Spell | 51 | a spell on the struck actor |
| Apply Bashing Spell | 52 | a spell on the bashed actor |
| Apply Weapon Swing Spell | 67 | a spell on the actor an enemy swings at |
| Mod Armor Rating | 85 | each worn piece, after tempering |

`Apply Combat Hit Spell` needs a weapon in the hitting hand, so a bare-handed hit and a bash cast
nothing. The damage and critical entry points do count for bare hands.

The game reads the `IsAttackType` keyword from the race's attack data.

A deflected arrow does no damage and reports no hit.

## Spells

A spell the player or an NPC casts lands its effects scaled by the caster's and the target's
perks. The spell is bound as a base form, and `EPMagic_*` conditions read it.

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Spell Magnitude | 29 | each effect's magnitude, caster's perk, target bound |
| Mod Spell Duration | 30 | each effect's duration, caster's perk, target bound |
| Mod Incoming Spell Magnitude | 41 | each effect's magnitude, target's perk |
| Mod Spell Cost | 38 | the magicka cost |
| Can Dual Cast Spell | 75 | whether both hands cast the spell as one dual cast; above 0 allows it |
| Mod Player Magic Slowdown | 70 | the player's share of normal speed under Slow Time, on a base of 0.7 ([archetypes](../magic/archetypes.md#world)) |
| Mod Commanded Actor Limit | 68 | how many summoned or reanimated actors a caster commands, on a base of 1 ([archetypes](../magic/archetypes.md#world)) |
| Apply Reanimate Spell | 53 | a spell on the actor a Reanimate effect raised, caster's perk |
| Mod Ward Magicka Absorption Pct | 71 | the share of a warded spell given back as magicka, ward holder's perk |
| Mod Soul Gem Recharge | 49 | the charge a soul gem gives back, the recharged weapon bound as the item |
| Mod Soul Pct Captured to Weapon | 78 | the share of a victim's soul that goes into the killer's weapon, victim as target |
| Mod Enchantment Power | 77 | the power of a new enchantment, base and item bound ([enchanting](../items/enchanting.md)) |
| Mod # Applied Enchantments Allowed | 80 | how many bases one new enchantment may combine |
| Mod Shout OK | 82 | whether the player may shout, on a base of 0; above 0 allows it ([shouts](../magic/shouts.md)) |

The scaling applies to a cast spell or scroll, on a projectile hit and on a self cast. A drunk
potion takes Mod Spell Magnitude and Mod Spell Duration from the drinker's perks, with the potion
bound as the spell. Its `HasKeyword` reads the keywords of its effects, so Catalyst's test of
`MagicAlchBeneficial` and `MagicAlchDurationBased` works. A potion skips Mod Incoming Spell
Magnitude: the Atronach Stone's perk halves it with no condition, which would halve every drink.
`EPMagic_SpellHasKeyword` reads the same keywords; the other `EPMagic_*` conditions fail on a
potion. A worn or weapon enchantment and a perk ability apply as authored.

## Barter

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Buy Prices | 8 | the buy modifier, merchant bound as the target |
| Mod Sell Prices | 60 | the sell modifier, merchant bound as the target |
| Mod Player Intimidation | 43 | the intimidation check |
| Mod Bribe Amount | 46 | the bribe price |

## Crafting

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Tempering Health | 76 | a factor on the part of the best quality above 1.1, item bound |
| Mod Spell Range (Target Loc.) | 88 | a target-location cast's range, spell bound ([runes](../magic/spell-delivery.md#target-location-and-runes)) |
| Modify Max Placeable Mines | 19 | the player's rune limit, from `iMaxPlayerRunes` ([runes](../magic/spell-delivery.md#target-location-and-runes)) |
| Mod Ingredients Harvested | 87 | how many times a plant's produce is granted, produce bound as the item |

The entry point starts at 1. The steel and advanced smithing perks multiply it by 2 for their
material, and Fortify Smithing multiplies it by `1 + Smithing Modifier / 100`. The result
multiplies the part of the best quality above 1.1 (see [crafting](../items/crafting.md#tempering)).

## Alchemy

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Alchemy Effectiveness | 66 | a factor on power for each effect, the brew bound for the EPAlchemy conditions |
| Mod Initial Ingredient Effects Learned | 72 | how many first effects eating an ingredient teaches |
| Purify Alchemy Ingredients | 73 | above 0, a potion keeps only good effects and a poison only bad |
| Mod Poison Dose Count | 83 | the hits one applied poison lasts, poison bound as the item |
| Mod Potions Created | 89 | how many items one brew makes, made item bound |

Each starts at 1, except Purify, which starts at 0. The rules are on [alchemy](../items/alchemy.md).

## Animation

| Entry point | Id | Where |
| --- | --- | --- |
| Set Boolean Graph Variable | 54 | each passing perk's text names a player graph variable set true |

The perks are read every frame. A variable whose perk stops passing goes back to false: Ranger's
`bPerkQuickShot` holds only while the player does not sneak. Vanilla uses `bPerkShieldCharge`,
`bPerkQuickdraw` and `bPerkQuickShot`.

## Armour weight

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Armor Weight | 32 | each worn armour piece, item bound |

Conditioning and Unhindered set worn heavy or light armour to 0. The perk weight counts in the
carried total, which the inventory menus, `IsOverEncumbered` and fast travel read, and in the
movement noise of detection. A carried piece that is not worn keeps its record weight.

## Stealth

| Entry point | Id | Where |
| --- | --- | --- |
| Mod Detection Sneak Skill | 57 | the sneaker skill in the detection value |
| Mod Detection Light | 47 | the target's light level, before the clamp to 1 |
| Mod Detection Movement | 48 | the movement part of the sound term |
| Mod Spell Casting Sound Event | 55 | a factor on a cast's action sound, spell bound |
| Apply Sneaking Spell | 69 | the chosen spell, cast on the player on the frame sneak starts |

Quiet Casting sets Mod Spell Casting Sound Event to 0. The entry point does not change the sound
that plays; the player hears the same cast sound. It decides only whether the cast makes a noise
that others can detect. With 0 there is no noise. With any other value there is the full noise, so
0.5 does not halve it.

## Activation

| Entry point | Id | Where |
| --- | --- | --- |
| Filter Activation | 74 | the use-key gate, before the lock check, activated reference bound as the target |
| Set Activate Label | 81 | the prompt label of the crosshair target, target bound |
| Allow Mount Actor | 91 | above 0, the player may mount a dragon, dragon bound as the target ([riding](../world/riding.md)) |

A non-zero Filter Activation value blocks the press. No event follows, as for a locked door,
but no lock notice shows. Vanilla uses it to stop a werewolf opening doors and containers.

## Skill books

| Entry point | Id | Where |
| --- | --- | --- |
| Adjust Book Skill Points | 5 | the levels a first read of a skill book adds, book bound as the item |

A skill book raises its skill one level the first time it is read (UESP "Skyrim:Skill Books"). The
entry point starts at 1; the Black Book reward adds 1. The read mark is the spellbook's, so a book
counts once per save.
