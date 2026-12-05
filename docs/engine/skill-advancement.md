---
type: Subsystem
title: Skill advancement
description: How using a skill becomes skill experience, where it is stored, what crossing a
  threshold does to the skill and the character level, and which actions report a use.
tags: [engine, progression, skills, leveling, combat, magic, actor-values]
---

# Skill advancement

Skills improve by use. The path:

1. A system that performs an action reports it.
2. The skill's own numbers turn it into experience.
3. The experience builds up on the skill.
4. Crossing the threshold raises the skill by one point, and banks that point's worth toward the
   character level.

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
Skill Improve Offset 300) from level 15 to 16: 0.25 * 15^1.95 + 300 = 349.1267420446517". OpenSky
follows the worked example, because it has numbers, and a test checks that number.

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

## Where experience is stored

In the eighteen "Skill Advance" actor values, indices 114 to 131. They are in the same order as the
skills at 6 to 23.

A separate world state component was the other option, and was rejected:

1. The vanilla table already has these slots for exactly this number. A second store could disagree
   with them.
2. `GetActorValue OneHandedSkillAdvance` is a question scripts and the console can ask. This way the
   answer is the same number the runtime spends.
3. Actor values are already logged and saved, so skill progress survives a load with no new save
   chunk.

The cost: a script can write skill progress with `SetActorValue`, as vanilla also allows. The write
is stored as a distance from the record value, like a trained point
([actor values](actor-values.md)).

The cost of the next point uses the base skill, never the modified one. A Fortify One-Handed potion
raises damage, not the number of blows the next point needs.

## Reporting a use

One reporting call, with an empty default, is shared by melee, the combat loop, projectiles, and
casting. The game view implements it once. So a swing, a blow taken, an arrow, and a spell reach the
same thresholds by one path, and a test scene with no progression reports nothing.

A use event has who acted, the kind of action, and its base experience. It does not name a skill.
A weapon's skill depends on its animation type, and armor's skill on what the target wears. Only
the session knows those.

Only the player advances: "for the player only" (<https://ck.uesp.net/wiki/AdvanceSkill_-_Game>).
NPC skills come from their records. Every dropped use is counted: an NPC's use, an action no skill
claims, an empty amount, and a skill with no `AVSK` in the load order.

## What each action is worth

UESP gives the unit per skill. Its note: "'Raw damage' refers to the damage before armor is taken
into account."

| Action | Skill | Base experience |
| --- | --- | --- |
| Melee hit that lands | One-Handed or Two-Handed, by animation type | The weapon's base damage |
| Arrow that lands | Archery | The bow's base damage |
| Blow blocked | Block | Raw damage the block took, times `fBlockSkillUseMult` (2) with a shield or `fWeaponBlockSkillUseMult` (1) with a weapon |
| Bash that lands | Block | `fShieldBashSkillUseBase` (5) with a shield, `fWeaponBashSkillUseBase` (1) without |
| Blow taken in armor | Heavy or Light Armor, by a roll | Raw damage of the blow |
| Spell cast | The effect's `MGEF` magic skill | Spell base cost times the effect's skill usage multiplier |
| Held spell, per step | The same | Magicka spent, times the same multiplier |
| Lock picked | Lockpicking | `fSkillUsageLockPick<band>`: 2, 3, 5, 8, 13 from Novice to Master |
| Lockpick broken | Lockpicking | `fSkillUsageLockPickBroken`, 0.25 |
| Item bought or sold | Speech | One copy's base value, once per trade |
| Speech check won | Speech | 75 times the player's base Speech |
| Item pickpocketed | Pickpocket | The item's value times the count, or the gold taken |

- A weapon skill counts only when the blow hits something that has health ("against valid
  targets"), and always at base damage: "Boosting weapon damage via skill perks or equipment
  enchantments does not result in more XP per strike, nor does improving your weapons at a
  grindstone."
- Unarmed hits, staves, torches, and shields give nothing. "Unarmed combat does not have its own
  skill tree and cannot be developed like other skills."
- Skyrim.esm carries none of the Block settings, so OpenSky keeps the engine values. The CK wiki
  [settings list](https://ck.uesp.net/wiki/Category:Settings) gives `fShieldBashSkillUseBase` 5
  ("Experience for using shield bash"), `fWeaponBashSkillUseBase` 1, `fWeaponBlockSkillUseMult` 1
  ("Experience multiplier for blocking"), and a `...Base` or `...Mult` partner of 0 for each.
  OpenSky reads each pair as `base + mult * damage`; with the partners at 0 the damage term does
  not matter. `fBlockSkillUseMult` 2 comes from UESP [Block](https://en.uesp.net/wiki/Skyrim:Block)
  alone: "Blocking with a shield grants 2 times the XP compared to blocking with a weapon".
  [Leveling](https://en.uesp.net/wiki/Skyrim:Leveling) agrees on "5 base XP for a shield bash".
- A bash teaches Block and not the weapon's skill. This is our reading: UESP names Block as the
  skill a bash trains and says nothing of the weapon skill.
- Casting counts per effect, not per spell, because the Creation Kit puts both values on the
  `MGEF`: "Magic Skill: The Skill associated with the effect ... will accumulate Skill Uses from
  it", and "Skill Usage Mult: For Spells, a multiplier to the Skill Uses ... that casting this
  effect will give the player" (<https://ck.uesp.net/wiki/Magic_Effect>). A spell with effects of
  two schools raises both.

## Armor: the slot roll

The talk page of UESP [Heavy Armor](https://en.uesp.net/wiki/Skyrim_talk:Heavy_Armor), section
"Reverse-engineering", describes how one blow picks its skill. OpenSky follows it:

- Count the armoured body slots of each kind. A body (torso) piece counts twice. A shield,
  clothing, and a piece with zero armour value do not count.
- Roll a whole number from 0 to 5. Below the light count gives Light Armor; below light plus
  heavy gives Heavy Armor; otherwise the blow teaches nothing.
- The experience is the blow's alone. More armour raises the chance of a credit, not its size.

This is a community description of observed behaviour, not a quote from the game. It explains the
main page's "the number of items worn does increase XP gained" and "only one skill" at once.

## Crossing the threshold

Experience is spent one point at a time, so one big use can cross several points. The rest carries to
the next level, as the wiki's totals require ("Cumulative XP from Y to X = Cumulative(X) -
Cumulative(Y)"). Experience exactly equal to the cost gives one point and carries nothing. A skill at
the limit gains nothing and carries nothing.

Each point raises the base skill by one, stored as a distance from the record value. So a trained
skill survives a level change, a race change, or a new load order.

A skill that gains a level shows a HUD notice from the `sSkillIncreased` setting, "%s Increased to
%i", with the skill name and its new level. A character level gained the same way shows
`sLevelUpAvailable`. The game's own level-up screen is not built, so this notice is OpenSky's
reading of where that setting appears.

## Experience multipliers

Rested, Well Rested, Lover's Comfort, and the Guardian Stones are not numbers in the engine.
Each is a spell whose magic effect has a "perk to apply" (`MGEF DATA`). While the effect is
active, its holder owns that perk. The perk changes the experience of each use through the
`Mod Skill Use` entry point (22), observed in the install:

| Spell | Perk | Function | Value |
| --- | --- | --- | --- |
| `Rested` | `RestedPerk` | multiply value | 1.05 |
| `WellRested` | `RestedWellPerk` | multiply value | 1.10 |
| `MarriageRested` | `RestedMarriagePerk` | multiply value | 1.15 |
| `doomWarriorAbility` | `doomWarriorPerk` | multiply value | 1.2 |

The stones' perks choose their skills with condition 681 `EPMagic_IsAdvanceSkill`, in an OR
group. Conditions 691 and 692 ask about the object and the action of the use
([condition functions](condition-functions.md)). Every use passes its skill, its action
(normal, power attack, bash, lock picked, lockpick broken), and its object where one exists.
A melee hit reports a power attack as the power-attack action and a bash as the bash action. A
power bash reports the bash action, because the action list has no power-bash value. A melee hit
names its weapon as the object; a bash names none.

An effect whose archetype OpenSky does not implement still becomes active when it carries a
perk, because the perk is the whole point of the effect.

The Rested spells come from sleeping in vanilla (`PlayerSleepQuestScript`). `Update.esm` points
`WellRested` at `RestedWellSkillEffect`, whose perk is `RestedWellPerk`; `Skyrim.esm` alone
gives it `RestedPerk`. The Survival Mode plugin adds a second effect, chosen by its own global.

## Character experience

Each point banks `level * fXPPerSkillRank` toward the character level. A skill point that crosses
the character threshold does not raise the level in the same call. The level waits until the
player opens the skills menu, which applies every earned level at once. See
[character leveling](character-leveling.md).

Without character leveling (as in tests of skills alone), the experience is still computed and
reported, but not banked.

## Papyrus

| Function | Unit | Effect |
| --- | --- | --- |
| `Game.AdvanceSkill(asSkillName, afMagnitude)` | Skill use | Converted through `AVSK`. May or may not reach the threshold |
| `Game.IncrementSkill(asSkillName)` | One whole point | Raises the skill and banks character experience. Leaves stored progress alone |
| `Game.IncrementSkillBy(asSkillName, aiCount)` | `aiCount` whole points | `IncrementSkill` repeated, at most 100 times, because a skill stops at 100 |

`IncrementSkill` leaves progress alone on purpose. The point came from a trainer, a book, or a quest,
not from use. Spending the stored progress would take away something the point did not pay for.

Both act on the player only. Both refuse a name that is not one of the eighteen skills, and refuse
when the session has no progression. Names use the record names too, so the wiki's
`Game.AdvanceSkill("Marksman", 50.0)` raises Archery ([actor values](actor-values.md) lists
the names).

UESP [Leveling](https://en.uesp.net/wiki/Skyrim:Leveling) gives the Speech and Pickpocket units: "1
base XP per gold used in transactions", "75 * Speech level base XP for passing Speech checks", and
"1 base XP per gold value stolen". OpenSky counts a trade by one copy's base value, not the price
paid. The CK settings list a `fPickpocketSkillUsesCurve` of 0.8 that UESP does not explain; OpenSky
does not apply it.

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

Crafting, Sneak, and Destruction's difficulty change report their skill use too.
