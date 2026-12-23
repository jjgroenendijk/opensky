---
type: Game Behaviour
title: Leveled lists
description: How a leveled list rolls against the player level, the encounter zone, a placed actor's
  difficulty, and the special loot formula.
tags: [engine, actors, inventory, leveling]
---

# Leveled lists

A leveled list (`LVLN` actors, `LVLI` items, `LVSP` spells) picks entries by level. The record
layout is on [actor records](../formats/actors.md). This page gives the rules of one roll.

Sources: UESP "Skyrim:Leveled Lists" (<https://en.uesp.net/wiki/Skyrim:Leveled_Lists>), the
Creation Kit pages "LeveledItem" (<https://ck.uesp.net/wiki/LeveledItem>), "LeveledCharacter"
(<https://ck.uesp.net/wiki/LeveledCharacter>), and "Encounter Zone"
(<https://ck.uesp.net/wiki/Encounter_Zone>).

## One roll

A request gives a level and a count.

- Chance none: the list gives nothing with this chance in percent. `LVLG` names a global that
  replaces `LVLD`.
- The level filter: only entries at or below the level are candidates.
- Without "all levels" (`LVLF` `0x01`), only the candidates with the highest entry level stay.
  Example: entries at levels 1, 2, 2, and 4, asked at level 3, choose between the two level 2
  entries.
- One candidate is chosen with equal chance. A list that names one item twice doubles its
  chance.
- The count: the chosen entry's count times the asked count.
- "Each" (`0x02`): the asked count is the number of separate rolls, each with count 1.
- "Use all" (`0x04`): every entry, whatever its level, each times the asked count.
- "Special loot" (`0x08`): the roll uses the special loot level below instead of the asked
  level.

A nested list rolls the same way, asked with the count of the entry that named it.

### Special loot

From the Creation Kit page "LeveledItem", with the input level as the asked level:

```text
low   = player × fSpecialLootMinPCLevelMult + fSpecialLootMinPCLevelBase
        + fSpecialLootMinZoneLevelBase + input × fSpecialLootMinZoneLevelMult
high  = player × fSpecialLootMaxPCLevelMult + fSpecialLootMaxPCLevelBase
        + fSpecialLootMaxZoneLevelBase + input × fSpecialLootMaxZoneLevelMult
level = low + (high − low) × |draw| ^ fSpecialLootWeighting,  draw in −0.5 ..< 0.5
```

`Skyrim.esm` sets four of these: `MinPCLevelMult` 0.6, `MinZoneLevelMult` 0.4,
`MaxZoneLevelMult` 1, and `Weighting` 4. The others read 0.

## The level a roll asks at

- An item list in a container, an outfit, an actor's carried items, or an actor's spell list
  asks at the encounter level of where its owner stands.
- A harvested plant asks at the player's own level.
- The death item (`NPC_ INAM`, a Traits-tab field) asks at the actor's own level. It goes into
  the actor's inventory when it dies, rolled once. An actor that is placed dead gets it when it
  resets. An entry with [owner data](../formats/leveled-lists.md#owner-data) gives its items that
  owner, but only when it names the item directly. An item without owner data has no owner: the dead
  actor does not become its owner.
- The encounter level: the player level, raised to the zone's minimum when the player is
  below it, unless the zone has "match PC below minimum level", and capped at the zone's
  maximum when that is above 0. A place with no zone uses the player level. The zone is the
  reference's own `XEZN`, else the cell's, else the worldspace's.
- `iCalcLevelAdjustUp` is added and `iCalcLevelAdjustDown` subtracted. The Creation Kit page
  says only that they modify the encounter level; both are 0 in `Skyrim.esm`.

### Leveled actors

A placed actor's `XLCM` sets its difficulty. The `LVLN` hop in its template chain rolls at the
encounter level times the `fLeveledActorMult` setting of the difficulty, with the fraction dropped,
and at least 1:

| Difficulty | `XLCM` | Multiplier (`Skyrim.esm`) | Rule |
| --- | --- | --- | --- |
| Easy | 0 | 0.33 | Any entry at or below the level, as if "all levels" were set |
| Medium | 1 | 0.67 | Only the highest entry level at or below the level |
| Hard | 2 | 1 | The same as medium |
| Very hard | 3 | 1.25 | The next entry level above the level, else the highest entry level |
| None | absent | 1 | The list's own "all levels" flag decides |

For the first four, the rule replaces the "all levels" flag of the list, also in nested lists.
`fLevelScalingMult` is not a second factor. It counts only in the encounter level of a zone. The
encounter level, with its zone rules, is on [alias
fills](../quests/alias-fills.md#create-reference-to-object).

The game makes a new base record for each placed leveled actor, and keeps what it rolled
until the cell resets.

## Script changes

Scripts change a list in two ways. `AddForm` adds an entry with a level and, on a `LeveledItem`, a
count. `GlobalVariable.SetValue` changes the global an `LVLG` names. An added entry comes after the
plugin entries.

Papyrus `GetLeveledActorBase` answers the `NPC_` the last leveled hop of the actor's chain
chose (<https://ck.uesp.net/wiki/GetLeveledActorBase_-_Actor>).

### Encounter level for scripts

Papyrus `ObjectReference.CalculateEncounterLevel(difficulty)` answers the level a leveled actor
at the reference would roll at. It takes the encounter level of where the reference stands,
multiplies it by the `fLeveledActorMult` of the difficulty, drops the fraction, and answers at
least 1. The difficulty uses the `XLCM` numbers: 0 easy, 1 medium, 2 hard, 3 very hard. Any other
number, such as the default 4, means no difficulty and a multiplier of 1.

Example: the player is level 20 in a zone with no limits. Difficulty 0 gives 20 x 0.33 = 6.6,
so the answer is 6. Difficulty 3 gives 25.
