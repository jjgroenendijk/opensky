---
type: Game Behaviour
title: Actor values
description: "How the game derives an actor value baseline from records: health, magicka, and stamina, the level spread, the other values, and resistances."
tags: [engine, actors, gameplay, stats, health, magicka, stamina, resistances, skills]
---

# Actor values

An actor value is one number on an actor, such as health, One-Handed skill, or fire resistance. The
vanilla table has 164 entries. This page covers what an actor value is before anything changes it:
its baseline, derived from records. The record layouts are on the [actor records](../formats/actors.md)
and [race and class](../formats/actors.md#race) pages.

Related pages:

- [Actor value store](actor-value-store.md): damage, modifiers, script writes,
  regeneration, the HUD bars, and saving.
- [Actor value names](actor-value-names.md): how a condition index and a Papyrus name find
  the same value.

## Health, magicka, and stamina

Every rule is quoted from an open source. The two constants come from game settings, not literals.

Without the `ACBS` auto-calc flag:

```text
value = race starting attribute + ACBS offset
```

"If the auto-calc flag for an NPC isn't set, all attributes are calculated just as: Attribute =
[Racial bonus] + [NPC offset]." (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CLAS>)

With it:

```text
magicka = race + offset + share(iAVDhmsLevelUp * (level - 1), class weights)
stamina = same
health  = same + fNPCHealthLevelBonus * (level - 1)
```

UESP: "Attribute = [Racial bonus] + [NPC offset] + 10\*(Level-1)/(Sum of class' attribute
weights)\*[Attribute weight]", and "The only difference for health is that health always receives an
additional 5 points per level, regardless of the class weights". The Creation Kit names both
constants: "all Actors gain 10 points to distribute per level (this value comes from the
iAVDhmsLevelUp game setting) ... NPC's get a bonus amount of health per level as set by the
fNPCHealthLevelBonus game setting; by default this is 5." (<https://ck.uesp.net/wiki/Class>)
`Skyrim.esm` sets both to these defaults. The player's base takes `fPCHealthLevelBonus` in place of
`fNPCHealthLevelBonus`. The install sets it to 0.

The level is the `ACBS` level word. A `PC Level Mult` actor multiplies the player's level by that
word over 1000, then clamps to Calc Min and Calc Max (<https://ck.uesp.net/wiki/Stats_Tab>). A zero
bound means no bound, because that is what the Creation Kit writes when a designer sets no clamp.
`PC Level Mult` implies auto-calc: "Note that if PC Level Mult is checked, Auto Calc Stats will
always be checked." (Same page.)

## Sharing out the level points

The per-level spread is not a multiply and round. UESP states "the exact method":

1. Hand out every complete set of points first: `floor(points / sum of weights) * weight` each.
2. Give the leftover out one at a time, looping over the attributes "ordered first in decreasing
   order of weight", with ties broken "in reverse actor value index order (stamina, magicka, then
   health)". No attribute gets more than its own weight in one pass.

The same order holds for skills. The Creation Kit's worked example breaks ties the other way (health
first), but gets the same numbers on every documented case, because ties only matter when the
leftover runs out mid-pass.

## Skills and attributes in the game

Without the `ACBS` auto-calc flag:

- A skill is the base skill plus the skill mod, both from `NPC_` `DNAM`. Race, class, and level
  add nothing.
- Health, magicka, and stamina are the race's starting value plus the `ACBS` offset. The three
  numbers in `DNAM` are ignored.

With the flag, the actor needs a race and a class. The base skills, the skill mods, and the three
attributes in `DNAM` are ignored. The calculated values replace them when the record loads:

```text
skill   = 15 + race bonuses for the skill + class share, at most 100
health  = race start + offset + (level - 1) x fNPCHealthLevelBonus + class share
magicka = race start + offset + class share
stamina = race start + offset + class share
```

The 15 and the 100 are built into the game. The skill shares divide
`iAVDSkillsLevelUp` (8) x (level − 1) points by the class skill weights. The attribute shares divide
`iAVDhmsLevelUp` (10) x (level − 1) points by the class attribute weights. The player's health
takes `fPCHealthLevelBonus`.

The game divides points like this:

1. Each value gets `floor(points / sum of weights)` x its weight.
2. Skill points above the cap of 100 go back. They are divided again among the skills that are
   below the cap and have a weight above 0.
3. The points left over are given out in order of weight, highest first. Each value gets at most
   as many as its weight.

Example: an actor of level 5 whose class has attribute weights health 2, magicka 1, and stamina 3
shares 40 points. Each value gets 6 x its weight: 12, 6, and 18. The 4 points left go to stamina
(3) and then health (1). The shares are health 13, magicka 6, and stamina 21.

The game calculates these values:

- when the record loads;
- when a template gives its stats. Use Stats copies the `DNAM` values, class, level, and offsets.
  A template with PC Level Mult forces the calculated way;
- when the level of a PC Level Mult actor is calculated again.

The level of a PC Level Mult actor is `floor(player level x level word x 0.001)`. Then the minimum
and the maximum apply, and 0 means no limit. Example: a player level of 25 and a level word of
1100 give `floor(27.5)`, so 27.

## How the formula was checked

The Creation Kit writes its own calculated health, magicka, and stamina into every `NPC_` `DNAM`.
That is an independent answer. Deriving every auto-calc `NPC_` in `Skyrim.esm` without `PC Level
Mult` and comparing gives 4,297 records: 4,271 exact and 26 explained.

The 26 all take their stats from one template, `EncBandit04TemplateMelee` (`0001E60D`), whose `DNAM`
disagrees with its own `ACBS`. `NordRace`'s 50 starting health plus its +125 offset is 175, and its
`DNAM` says 170. Its sibling `EncBandit03TemplateMelee` matches the formula exactly. So the formula
is right and the stored value is stale, which the Creation Kit says can happen: "one must refresh
the Stats Tab (click on another tab then back to the Stats Tab) to update Calculated Health,
Magicka, and Stamina if Attribute Offsets or underlying Race or Class Base Attributes change."
(<https://ck.uesp.net/wiki/Stats_Tab>)

Getting from 61 mismatches to 26 is what showed the `statsRace` rule on the
[actor records](../formats/actors.md) page.

## The other values

An untouched value reads a baseline from records, where records give one:

| Actor value | Source |
| --- | --- |
| Aggression, Confidence, Energy, Morality, Mood, Assistance (0 to 5) | `NPC_` `AIDT` bytes 0 to 5, through the template's Use AI Data flag; an actor with no `AIDT` reads Confidence 2 |
| The eighteen skills (6 to 23) | 15 + `RACE` `DATA` skill bonus + the class spread |
| `Speed Mult` (30) | `NPC_` `ACBS` 0x0E "Speed Multiplier" |
| `Carry Weight` (32) | `RACE` `DATA` 0x30 "Base Carry Weight" |
| `Unarmed Damage` (35) | `RACE` `DATA` 0x60 "Unarmed Damage" |
| `Mass` (36) | `RACE` `DATA` 0x34 "Base Mass" |
| `Bow Speed Bonus` (78) | GMST `fDefaultBowSpeedBonus`, 1 in `Skyrim.esm` |
| `Shout Recovery Mult` (86) | 1: Fortify Shouts lowers it "from its base value of 1.0" (UESP "Skyrim:Fortify Shouts") |
| `Attack Damage Mult` (154) | 1: "1 = default" (UESP "Actor Value Indices") |
| Everything else | 0 |

The skill formula is quoted: "Skill = 15 + [Racial bonus] + 8\*(Level-1)/(Sum of class' skill
weights)\*[Skill weight]" (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CLAS>). The leftover
points go out in order of weight, highest first. When weights are equal, the higher actor value
index goes first, as for the attributes. So Enchanting goes before One-Handed. The same page says
lower indices go first for skills, which is not what the game does. The 8 is `iAVDSkillsLevelUp`,
which `Skyrim.esm` sets to exactly that.

Example: `NordRace` gives Two-Handed +10, and One-Handed, Block, Smithing, Light Armor, and Speech
+5, as UESP documents. Every playable race gives 300 carry weight, mass 1, and a 35-point skill
bonus budget.

`Bow Speed Bonus` is the time scale while zoomed with a bow. The Steady Hand abilities lower it by
0.5 and 0.25 (UESP "Skyrim:Archery", bug notes), so its base must be 1, not 0.

Zero for everything else is a real value, not a placeholder. An actor value adds things up: a
resistance nothing grants is 0%, and a bonus nothing gives is +0.

`NPC_` `DNAM` has 18 base skills and 18 skill mods. Without the auto-calc flag, a skill is the base
plus the mod. With the flag, the game ignores both
([skills and attributes](#skills-and-attributes-in-the-game)).

## Resistances

A resistance actor value holds percentage points. `MGEF` `DATA` names the value an effect is resisted
by ("Resistance Actor Value"), so the resistance query takes an index, not a damage type.

The cap is 85%, and only for the player: "Resist Magic is capped at 85%. The cap only applies to
you; followers and enemies with 100% resistance are truly immune."
(<https://en.uesp.net/wiki/Skyrim:Resist_Magic>) Resist Poison has the same cap
(<https://en.uesp.net/wiki/Skyrim:Resist_Poison>). Resist Disease does not: "Resist Disease 100%
provides disease immunity ... values above 100% provide no additional benefit"
(<https://en.uesp.net/wiki/Skyrim:Resist_Disease>).

The install's full game setting table has no
resistance cap under any editor ID. The only two settings matching "resist" are the strings
`sMagicEffectResisted` and `sNormalWeaponsResisted`. So no plugin can change it.
Resistances multiply, Resist Magic first: "a 100-point Fire Damage spell would deal only 15 points
of damage with Resist Magic 85%; Resist Fire 85% would then reduce the 15 points by a further 85% to
2.25 points of final damage" (same page).

A negative resistance is a weakness, and it stays negative. UESP words Weakness to Fire as "Target
is `<mag>`% weaker to fire damage" (<https://en.uesp.net/wiki/Skyrim:Weakness_to_Fire>), and vanilla
writes it as a harmful value modifier on `Resist Fire`. So a target at -30 points reads -0.3 and
takes 130% damage. There is no lower limit, because no source states one: the cap only bounds the
resistant end. Two weaknesses multiply through the same rule, which matches "Weakness to fire is
strengthened by weakness to magic".

`Damage Resist` (39) is not a percentage resistance. It is an armor rating with its own formula and
its own 80% cap, which is a game setting (`fMaxArmorRating = 80`).
