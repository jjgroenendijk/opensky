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

The game makes a temporary actor base for each placed leveled actor, and keeps what it rolled
until the cell resets:

1. When the actor is set up and its base takes a leveled list as its template, the game rolls the
   list.
2. It makes a new base and copies the whole placed record into it.
3. For each [template flag](../actors/actor-resolution.md#template-chain) on the placed record, it
   copies that group of fields from the picked record. Without the flag, the placed record's own
   value stays. A picked record with a template of its own is filled in first.

So the name, which follows "use base data", and the race, which follows "use traits", can come from
different records.

The temporary base is a form of its own, with an ID from the counter for forms made during play. It
is neither the placed record nor the picked record. The low 24 bits of the ID run from 0x800 to
0x3FFFFE and then start again at 0x800. IDs in use are skipped.

On a reset, the game puts the placed record back, deletes the temporary base, and rolls again. The
new base is a new form. A save keeps the placed record, the picked record, and the changes to the
temporary base. Loading builds the base again from the same two records, without a new roll.

#### Placing an actor with a temporary base

A script can pass a temporary base to `PlaceAtMe` or `PlaceActorAtMe`. A temporary base still names
the leveled list as its template: the list at the end of the placed record's template chain, with
the template flags that every `NPC_` of the chain has set. So the new actor rolls for itself and
gets a temporary base of its own:

1. The list is rolled for the new actor. The level argument of `PlaceActorAtMe` is the difficulty of
   the roll. `PlaceAtMe` rolls with difficulty "none".
2. The old temporary base is copied whole.
3. For each template flag, that group of fields is copied from the newly picked record. A group
   without a flag keeps the value of the old temporary base, also one that a script changed.

With a count above 1, each copy rolls for itself. The record the new actor was placed with is the
old temporary base.

## Script changes

Scripts change a list in two ways. `AddForm` adds an entry with a level and, on a `LeveledItem`, a
count. `GlobalVariable.SetValue` changes the global an `LVLG` names. An added entry comes after the
plugin entries.

Papyrus `GetLeveledActorBase` answers the actor base that the actor uses at this moment, and makes
nothing new (<https://ck.uesp.net/wiki/GetLeveledActorBase_-_Actor>):

- For a leveled actor, that is its [temporary base](#leveled-actors). A comparison with a plugin
  record is always false. Each call answers the same form until the actor is rolled again.
- For any other actor, it is the normal `NPC_` record, such as the placed one.
- It answers None only when the actor has no base, or when the base is not an `NPC_`.

`ObjectReference.GetBaseObject` answers the record the actor was placed with, also for a leveled
actor. That record can itself be a temporary base, when a script [placed the actor with
one](#placing-an-actor-with-a-temporary-base).

**Death counts.** A death adds 1 only to the record the actor was placed with. The picked record and
the actor's own temporary base get nothing. `GetDeadCount` looks up exactly the base it is called
on, and a base with no deaths answers 0. The condition works the same way.

Example: a leveled bandit from the plugin dies. `GetLeveledActorBase().GetDeadCount()` answers 0.
The placed record has the count.

A resurrect takes 1 off the same record. Its test for a Unique base reads the base the actor uses
now, which is the temporary base.

**A deleted base.** A script variable keeps the ID of the form, not the form. When the temporary
base is deleted, the variable does not move to the actor's new base. A native call on it then fails,
and the script log gets "Unable to call (function) - no native object bound to the script object, or
object is of incorrect type". In some states the deletion is queued and happens a little later, so
the variable may still work for that short time.

### Encounter level for scripts

Papyrus `ObjectReference.CalculateEncounterLevel(difficulty)` answers the level a leveled actor
at the reference would roll at. It takes the encounter level of where the reference stands,
multiplies it by the `fLeveledActorMult` of the difficulty, drops the fraction, and answers at
least 1. The difficulty uses the `XLCM` numbers: 0 easy, 1 medium, 2 hard, 3 very hard. Any other
number, such as the default 4, means no difficulty and a multiplier of 1.

Example: the player is level 20 in a zone with no limits. Difficulty 0 gives 20 x 0.33 = 6.6,
so the answer is 6. Difficulty 3 gives 25.
