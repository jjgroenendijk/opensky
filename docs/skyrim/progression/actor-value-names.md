---
type: Game Behaviour
title: Actor value names
description: "How the game names an actor value in a condition and in a Papyrus script: the index table, the three older editor IDs, and the script names."
tags: [engine, actors, conditions, papyrus]
---

# Actor value names

Two places name an [actor value](actor-values.md) by its vanilla identity, and they spell it
differently. A `CTDA` condition parameter holds a signed index. A Papyrus native holds a name
string.

## The table

The index table is xEdit's `wbActorValueEnum`, from dev-4.1.6 `Core/wbDefinitionsTES5.pas`: 0
`Aggression` to 163 `Reflect Damage`, with -1 spelled `None`. The `Unknown NN` placeholders xEdit
keeps for indices Skyrim leaves unnamed stay in. Health is 24, magicka 25, and stamina 26 because
that file says so.

## Matching names

Three vanilla `AVIF` records use an older vocabulary in their editor IDs: `AVMarksman`,
`AVSpeechcraft`, and `AVMysticism`. The mapping was read from the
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

The whole name must be equal. Spaces count, and the game trims nothing. The editor ID of a record
is never used. An unknown name logs `Actor value "<name>" does not exist.`, and then a getter
returns 0 and a setter does nothing. A "set" call with an empty name logs
`Cannot SetActorValue with None ActorValue`.

### All script names

| Index | Names |
| --- | --- |
| 0 to 5 | `Aggression`, `Confidence`, `Energy`, `Morality`, `Mood`, `Assistance` |
| 6 to 11 | `OneHanded`, `TwoHanded`, `Marksman`, `Block`, `Smithing`, `HeavyArmor` |
| 12 to 17 | `LightArmor`, `Pickpocket`, `Lockpicking`, `Sneak`, `Alchemy`, `Speechcraft` |
| 18 to 23 | `Alteration`, `Conjuration`, `Destruction`, `Illusion`, `Restoration`, `Enchanting` |
| 24 to 29 | `Health`, `Magicka`, `Stamina`, `HealRate`, `MagickaRate`, `StaminaRate` |
| 30 to 35 | `SpeedMult`, `InventoryWeight`, `CarryWeight`, `CritChance`, `MeleeDamage`, `UnarmedDamage` |
| 36 to 38 | `Mass`, `VoicePoints`, `VoiceRate` |
| 39 to 45 | `DamageResist`, `PoisonResist`, `FireResist`, `ElectricResist`, `FrostResist`, `MagicResist`, `DiseaseResist` |
| 46 to 49 | `PerceptionCondition`, `EnduranceCondition`, `LeftAttackCondition`, `RightAttackCondition` |
| 50 to 52 | `LeftMobilityCondition`, `RightMobilityCondition`, `BrainCondition` |
| 53 to 58 | `Paralysis`, `Invisibility`, `NightEye`, `DetectLifeRange`, `WaterBreathing`, `WaterWalking` |
| 59 to 63 | `IgnoreCrippledLimbs`, `Fame`, `Infamy`, `JumpingBonus`, `WardPower` |
| 64 to 67 | `RightItemCharge`, `ArmorPerks`, `ShieldPerks`, `WardDeflection` |
| 68 to 77 | `Variable01` to `Variable10`, with two digits |
| 78 to 83 | `BowSpeedBonus`, `FavorActive`, `FavorsPerDay`, `FavorsPerDayTimer`, `LeftItemCharge`, `AbsorbChance` |
| 84 to 88 | `Blindness`, `WeaponSpeedMult`, `ShoutRecoveryMult`, `BowStaggerBonus`, `Telekinesis` |
| 89 to 92 | `FavorPointsBonus`, `LastBribedIntimidated`, `LastFlattered`, `MovementNoiseMult` |
| 93 to 95 | `BypassVendorStolenCheck`, `BypassVendorKeywordCheck`, `WaitingForPlayer` |
| 96 to 113 | The 18 skill stems below, each with `Mod` at the end |
| 114 to 131 | The same stems, each with `SkillAdvance` at the end |
| 132 to 134 | `LeftWeaponSpeedMult`, `DragonSouls`, `CombatHealthRegenMult` |
| 135 to 152 | The same stems, each with `PowerMod` at the end |
| 153 to 157 | `DragonRend`, `AttackDamageMult`, `HealRateMult`, `MagickaRateMult`, `StaminaRateMult` |
| 158 to 163 | `WerewolfPerks`, `VampirePerks`, `GrabActorOffset`, `Grabbed`, `DEPRECATED05`, `ReflectDamage` |

The 18 stems, in order, are `OneHanded`, `TwoHanded`, `Marksman`, `Block`, `Smithing`,
`HeavyArmor`, `LightArmor`, `PickPocket`, `Lockpicking`, `Sneak`, `Alchemy`, `Speechcraft`,
`Alteration`, `Conjuration`, `Destruction`, `Illusion`, `Restoration`, and `Enchanting`. Example:
index 98 is `MarksmanMod`, and index 142 is `PickPocketPowerMod`.

### Rules of the script calls

- The "force", "mod", "damage", and "restore" calls are refused for `Aggression`, `Confidence`,
  `Morality`, `Mood`, and `Assistance`. The log says
  `Actor value "<name>" cannot be modified in scripts.`, and nothing changes.
- The "set" call works for these five, but only with a whole number from 0 to one below the count
  of named levels: `Aggression` 4, `Confidence` 5, `Morality` 4, `Mood` 9, `Assistance` 3. Another
  value is logged as illegal, and nothing changes. So `SetActorValue("Aggression", 3)` works and
  `SetActorValue("Aggression", 4)` does not.
- "Force" adds a permanent change of (wanted value − current value). Example: forcing 100 on a
  value that now reads 80 adds 20.
- "Restore" uses the size of the number, without its sign. For `ShoutRecoveryMult` and
  `MovementNoiseMult` the direction is reversed.
- The "maximum" getter gives the permanent value plus the temporary changes. Damage is not counted.

`Game.AdvanceSkill` logs `Actor value "<name>" is not a Skill.` for a value that is not a
skill. With an amount of 0 or less it logs "Invalid skill advancement amount, must be
positive." and does nothing.

The Creation Kit wiki lists the script names (<https://ck.uesp.net/wiki/Actor_Value>). These differ
from xEdit's spelling in more than spaces:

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

`Skyrim.esm` has 607 `GetActorValue` and `GetActorValuePercent` conditions. 68 name a primary and
539 name another actor value.
