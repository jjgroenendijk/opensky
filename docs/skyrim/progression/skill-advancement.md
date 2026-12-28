---
type: Game Behaviour
title: Skill advancement
description: How using a skill becomes skill experience, what crossing a threshold does to the skill and the character level, and which actions report a use.
tags: [engine, progression, skills, leveling, combat, magic, actor-values]
---

# Skill advancement

Skills improve by use. The skill's own numbers turn a use into experience, the experience
builds up on the skill, and crossing the threshold raises the skill by one point and banks that
point's worth toward the character level.

The actor value table is on the [actor values](actor-values.md) page. The `AVIF` record,
whose `AVSK` field holds the four numbers per skill, is on the
[actor value information](../formats/actor-value-information.md) page.

## Formulas

All three come from UESP [Skyrim:Leveling](https://en.uesp.net/wiki/Skyrim:Leveling):

| Question | Formula |
| --- | --- |
| What is one use worth? | `Skill Use Mult * amount + Skill Use Offset` |
| What does the next level cost? | `Skill Improve Mult * level ^ fSkillUseCurve + Skill Improve Offset` |
| What does a skill point bank? | `Skill level acquired * fXPPerSkillRank` |

The wiki text writes the cost curve with `(level-1)^1.95`. But its worked example, its graph, and
its totals all use the current level: "if you want to level Lockpicking (Skill Improve Mult 0.25,
Skill Improve Offset 300) from level 15 to 16: 0.25 * 15^1.95 + 300 = 349.1267420446517".

## The numbers

The four numbers per skill come from `AVSK` in the user's install. Vanilla values
(`make run-cli ARGS="record show AVOneHanded"`):

| Skill | Use mult | Use offset | Improve mult | Improve offset |
| --- | --- | --- | --- | --- |
| One-Handed | 6.3 | 0 | 2 | 0 |
| Archery (`AVMarksman`) | 9.3 | 0 | 2 | 0 |
| Block | 8.1 | 0 | 2 | 0 |
| Heavy Armor | 3.8 | 0 | 2 | 0 |
| Destruction | 1.35 | 0 | 2 | 0 |
| Lockpicking | 45 | 10 | 0.25 | 300 |
| Smithing | 160 | 0 | 0.25 | 300 |

Smithing differs from the wiki's table, which says 1 and notes "in the original Skyrim.esm the skill
use multiplier is 160". The install says 160, and the install wins.

Two game settings:

| Setting | Vanilla | Default |
| --- | --- | --- |
| `fSkillUseCurve` | 1.95 | 1.95 |
| `fXPPerSkillRank` | Not in the plugins | 1, from UESP |

The skill limit of 100 is not a setting either. No game setting names it, and UESP states it in
text.

Only the player advances: "for the player only" (<https://ck.uesp.net/wiki/AdvanceSkill_-_Game>).
NPC skills come from their records.

## What each action is worth

UESP gives the unit per skill. Its note: "'Raw damage' refers to the damage before armor is taken
into account."

| Action | Skill | Base experience |
| --- | --- | --- |
| Melee hit that lands | One-Handed or Two-Handed, by animation type | The weapon's base damage |
| Arrow that lands | Archery | The bow's base damage |
| Hit blocked, melee or arrow | Block | The damage before armour, less the damage that lands. A shield and a weapon count the same |
| Bash that lands | Block | `fShieldBashSkillUseBase` (5) with a shield, `fWeaponBashSkillUseBase` (1) without |
| Blow taken in armor | Heavy or Light Armor, by a roll | Raw damage of the blow |
| Spell cast | The effect's `MGEF` magic skill | Spell base cost times the effect's skill usage multiplier |
| Held spell, per step | The same | Magicka spent, times the same multiplier |
| Lock picked | Lockpicking | `fSkillUsageLockPick<band>`: 2, 3, 5, 8, 13 from Novice to Master |
| Lockpick broken | Lockpicking | `fSkillUsageLockPickBroken`, 0.25 |
| Item bought or sold | Speech | One copy's game value, once per trade ([trades](#trades)) |
| Speech check won | Speech | 75 times the player's base Speech |
| Item pickpocketed | Pickpocket | The item's value times the count, or the gold taken |

### Trades

A buy and a sale work the same way. One confirmed trade gives one skill use. The amount is the game
value of one copy of the item: the record value plus its enchantment, changed by its temper, and
rounded to 0.1. The number of copies and the price paid do not matter. The normal rule then
applies: `amount x Speech use mult + Speech use offset`.

Example: selling 10 items of value 30 for 9 gold each gives a use of 30, not 90 or 300.

- A weapon skill counts only when the blow hits something that has health ("against valid
  targets"), and always at base damage: "Boosting weapon damage via skill perks or equipment
  enchantments does not result in more XP per strike, nor does improving your weapons at a
  grindstone."
- Unarmed hits, staves, torches, and shields give nothing. "Unarmed combat does not have its own
  skill tree and cannot be developed like other skills."

- Skyrim.esm carries none of the Block settings. The CK wiki
  [settings list](https://ck.uesp.net/wiki/Category:Settings) gives `fShieldBashSkillUseBase` 5
  ("Experience for using shield bash"), `fWeaponBashSkillUseBase` 1, `fWeaponBlockSkillUseMult` 1
  ("Experience multiplier for blocking"), and a `...Base` or `...Mult` partner of 0 for each.
  The amount is on [race data](../formats/race-data.md). UESP
  [Block](https://en.uesp.net/wiki/Skyrim:Block) says "Blocking with a shield grants 2 times the XP
  compared to blocking with a weapon". The game uses the same two settings for both.
  [Leveling](https://en.uesp.net/wiki/Skyrim:Leveling) agrees on "5 base XP for a shield bash".

- Casting counts per effect, not per spell, because the Creation Kit puts both values on the
  `MGEF`: "Magic Skill: The Skill associated with the effect ... will accumulate Skill Uses from
  it", and "Skill Usage Mult: For Spells, a multiplier to the Skill Uses ... that casting this
  effect will give the player" (<https://ck.uesp.net/wiki/Magic_Effect>). A spell with effects of
  two schools raises both.

## Armor: the slot roll

The talk page of UESP [Heavy Armor](https://en.uesp.net/wiki/Skyrim_talk:Heavy_Armor), section
"Reverse-engineering", describes how one blow picks its skill:

- Count the armoured body slots of each kind. A body (torso) piece counts twice. A shield,
  clothing, and a piece with zero armour value do not count.
- Roll a whole number from 0 to 5. Below the light count gives Light Armor; below light plus
  heavy gives Heavy Armor; otherwise the blow teaches nothing.
- The experience is the blow's alone. More armour raises the chance of a credit, not its size.

This is a community description of observed behaviour, not a quote from the game. It explains the
main page's "the number of items worn does increase XP gained" and "only one skill" at once.

## Crossing the threshold

Experience is spent one point at a time, so one big use can cross several points. The rest carries
to the next level, as the wiki's totals require ("Cumulative XP from Y to X = Cumulative(X) -
Cumulative(Y)"). Experience exactly equal to the cost gives one point and carries nothing. A skill
at the limit gains nothing and carries nothing.

## Experience multipliers

Rested, Well Rested, Lover's Comfort, and the Guardian Stones are not numbers in the game.
Each is a spell whose magic effect has a "perk to apply" (`MGEF DATA`). While the effect is
active, its holder owns that perk. The perk changes the experience of each use through the
`Mod Skill Use` entry point (22):

| Spell | Perk | Function | Value |
| --- | --- | --- | --- |
| `Rested` | `RestedPerk` | multiply value | 1.05 |
| `WellRested` | `RestedWellPerk` | multiply value | 1.10 |
| `MarriageRested` | `RestedMarriagePerk` | multiply value | 1.15 |
| `doomWarriorAbility` | `doomWarriorPerk` | multiply value | 1.2 |

The stones' perks choose their skills with condition 681 `EPMagic_IsAdvanceSkill`, in an OR
group. Conditions 691 and 692 ask about the object and the action of the use
([condition functions](../scripting/condition-functions.md)). Every use passes its skill, its action
(normal, power attack, bash, lock picked, lockpick broken), and its object where one exists.

The Rested spells come from sleeping in vanilla (`PlayerSleepQuestScript`). `Update.esm` points
`WellRested` at `RestedWellSkillEffect`, whose perk is `RestedWellPerk`; `Skyrim.esm` alone
gives it `RestedPerk`. The Survival Mode plugin adds a second effect, chosen by its own global.

## Character experience

Each point banks `level * fXPPerSkillRank` toward the character level. A skill point that crosses
the character threshold does not raise the level in the same call. The level waits until the
player opens the skills menu, which gives one level and its attribute choice, then the next. See
[character leveling](character-leveling.md).

## Papyrus

| Function | Unit | Effect |
| --- | --- | --- |
| `Game.AdvanceSkill(asSkillName, afMagnitude)` | Skill use | Converted through `AVSK`. May or may not reach the threshold |
| `Game.IncrementSkill(asSkillName)` | One whole point | Raises the skill and banks character experience. Leaves stored progress alone |
| `Game.IncrementSkillBy(asSkillName, aiCount)` | `aiCount` whole points | `IncrementSkill` repeated, at most 100 times, because a skill stops at 100 |

`IncrementSkill` leaves progress alone on purpose. The point came from a trainer, a book, or a
quest, not from use. Spending the stored progress would take away something the point did not pay
for.

UESP [Leveling](https://en.uesp.net/wiki/Skyrim:Leveling) gives the speech check and pickpocket
units: "75 * Speech level base XP for passing Speech checks", and "1 base XP per gold value
stolen". The same page says "1 base XP per gold used in transactions". The game does not count the
gold paid ([trades](#trades)).

## Restoration

Restoration gains "1 base XP [per point of] damage healed by healing spells" (UESP
[Leveling](https://en.uesp.net/wiki/Skyrim:Leveling)). A healing effect is a beneficial value
modifier on Health whose magic skill is a skill. It reports the health it actually restored, times
the effect's skill usage factor, to its caster. Health past the maximum earns nothing. A healing
spell gives no experience for its magicka cost. Every other Restoration spell, such as a ward or
Turn Undead, earns experience by its magicka cost.

For an actor value effect, the game also works out a share from 0 to 1: the change the effect
really made, divided by the change it expected. The expected change is magnitude × frame seconds
for an effect applied over time, and the magnitude for one applied at once. The share is 1 when
the magnitude is about 0, and 0 when nothing changed. Example: a 10-point restore on an actor
missing 4 points has a share of 0.4. How the share feeds the experience was not traced.
