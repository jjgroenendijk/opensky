---
type: Subsystem
title: Actor value names
description: The one table that maps a condition's actor value index and a Papyrus actor value name
  to the same value, how names are matched, and the legacy names three AVIF records use.
tags: [engine, actors, conditions, papyrus]
---

# Actor value names

Two places name an [actor value](actor-values.md) by its vanilla identity, and they spell it
differently. A `CTDA` condition parameter holds a signed index. A Papyrus native holds a name
string. One table serves both.

## The table

The table is xEdit's `wbActorValueEnum`, from dev-4.1.6 `Core/wbDefinitionsTES5.pas`, copied as is:
0 `Aggression` to 163 `Reflect Damage`, with -1 spelled `None`. The `Unknown NN` placeholders xEdit
keeps for indices Skyrim leaves unnamed stay in. A table that renumbered around a gap would put every
later index one off. Health is 24, magicka 25, and stamina 26 because that file says so.

## Matching names

OpenSky's own lookups match a name with every character that is not a letter or digit removed,
and the rest in lower case. So xEdit's `One-Handed` and `OneHanded` are one name.

Three vanilla `AVIF` records use an older vocabulary in their editor IDs: `AVMarksman`,
`AVSpeechcraft`, and `AVMysticism`. Those three are mapped, through a separate lookup that only
[actor value information](../formats/actor-value-information.md) uses. The mapping was read from the
data: each record's own `FULL` string resolves through the `Skyrim.esm` string table to `Archery`,
`Speech`, and `Illusion`.

## Names in scripts

A Papyrus native such as `GetActorValue` or `Game.AdvanceSkill` takes the value as a name. The
game compares the name with one built-in name per actor value. The letter case does not
matter, and nothing else is ignored: the game knows no second spelling of a value.

The game's names of the 18 skills are `OneHanded`, `TwoHanded`, `Marksman`, `Block`,
`Smithing`, `HeavyArmor`, `LightArmor`, `Pickpocket`, `Lockpicking`, `Sneak`, `Alchemy`,
`Speechcraft`, `Alteration`, `Conjuration`, `Destruction`, `Illusion`, `Restoration`, and
`Enchanting`. So `Archery`, `Speech`, and `Mysticism` name no value in a script. A name the
game does not know gives no actor value, and the native logs an error and does nothing.

`Game.AdvanceSkill` logs `Actor value "<name>" is not a Skill.` for a value that is not a
skill. With an amount of 0 or less it logs "Invalid skill advancement amount, must be
positive." and does nothing.

The Creation Kit wiki lists the script names (<https://ck.uesp.net/wiki/Actor_Value>). These
differ from xEdit's spelling in more than spaces, so OpenSky maps them:

| Script name | xEdit name |
| --- | --- |
| `Marksman` | Archery |
| `Speechcraft` | Speech |
| `CritChance` | Critical Chance |
| `FireResist`, `ElectricResist`, `FrostResist` | Resist Fire, Resist Shock, Resist Frost |
| `MagicResist`, `DiseaseResist` | Resist Magic, Resist Disease |
| `MarksmanMod`, `SpeechcraftMod`, `SneakMod` and the other `<skill>Mod` names | The skill's "Modifier" value |
| `<skill>PowerMod` | The skill's "Power Modifier" value |

Example: the vanilla speech check scripts call `GetActorValue("Speechcraft")` and pass the
result to `Game.AdvanceSkill("Speechcraft", ...)`.

OpenSky differs in one point. For a value with no row above, it still accepts xEdit's spelling
with spaces and hyphens removed, because the game's full name list was not read. `Archery` and
`Speech` are refused, as in the game.

## Every index answers

Every entry in the table is stored ([actor value store](actor-value-store.md)). So the only
miss left is an index outside the table. A condition reports it as a false with a reason and a tally
bucket. A Papyrus native reports a failure and returns the call's declared default.

A value nothing authored reads 0, a skill reads the skill floor, and `Shout Recovery Mult` reads

1. UESP gives 1.0 as its base (<https://en.uesp.net/wiki/Skyrim:Fortify_Shouts>), and a
Fortify Shouts effect lowers it from there ([shouts](shouts.md)).

`Skyrim.esm` has 607 `GetActorValue` and `GetActorValuePercent` conditions. 68 name a primary and 539
name another actor value, and all of them resolve their parameter.
