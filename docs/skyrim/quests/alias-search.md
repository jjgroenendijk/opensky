---
type: Game Behaviour
title: Quest alias search
description: How the game fills a Find Matching Reference alias - the search steps and their order, the candidate tests, the pick, the condition work per candidate, the rules for references outside the loaded area, and the flags each fill type obeys.
tags: [engine, quests, aliases, conditions]
---

# Quest alias search

This page belongs to [quest state](state.md), which says when aliases fill.

## Find Matching Reference

An alias with no fill subrecord but with match conditions, or with a near alias (`ALNA`), is a
Find Matching Reference fill. Each
candidate runs the alias's match conditions with the candidate as subject, the quest as the
alias quest, and the aliases filled so far. A dead candidate needs "Allow Dead" (`FNAM` bit 4),
and a disabled one "Allow Disabled" (bit 7). A destroyed candidate needs "Allow Destroyed". Most
likely it is a reference with the destroyed mark that `SetDestroyed` sets and `GetDestroyed`
reads; its health and its destruction stage are not read. A candidate that another quest's alias
reserves needs "Allow Reserved". A reference another alias of
the quest holds needs "Allow Reuse in Quest". "Closest" (bit 13) takes the candidate nearest the
player; otherwise a random match fills the alias. The conditions run first, then these flag
checks. A deleted reference and the player are never candidates.

A dead actor that is [due to respawn](#an-actor-that-is-due-to-respawn) still passes without
"Allow Dead", when it is in memory.

The game searches in three steps. Every step that applies runs, and the candidates of all
steps go into one list:

1. The loaded area. In an interior, that cell. In an exterior, each attached cell of the loaded
   grid in grid index order (columns, then rows, not by distance), then the current
   worldspace's persistent cell if it is attached.
2. Unless "In Loaded Area" (bit 5) is set: every interior cell in memory, in data order, then
   every worldspace in data order. A worldspace gives its list of references first, then its
   persistent references by cell coordinate, x outer and y inner.
3. Unless "In Loaded Area" is set: the unique actors in the `LCUN` and `ACUN` lists of every `LCTN`,
   without the entries that are taken out. The other lists are not used, so this step finds only
   unique actors.

A pick from step 3 is a new stand-in actor with the right base, form ID, and location. It stands at
the map marker of the location, or at 0, 0, 0 when the location has none. It has no cell and no
worldspace. Then the data of its cell loads, and the real reference takes its place. When it cannot
be found, the alias becomes empty.

Inside a cell, references come in storage order. The list has no duplicate check, so a
reference that two steps see, such as a persistent reference in the loaded exterior, is in the
list twice and has twice the chance in a random pick.

The tests of each candidate have [an order](#order-of-the-tests). The player, a deleted reference, and
an empty entry are skipped first.

"Closest" (bit 13) takes the candidate with the smallest distance to the player among the step 1 and
step 2 candidates. A step 3 candidate has no place to measure, so it is never the closest. When only
step 3 has candidates, the alias stays empty. On a tie, the candidate found first wins. Without
"Closest", the pick is a uniform random index over the whole list. A pick that another alias of the
quest holds is dropped, and the pick is made again, unless "Allow Reuse in Quest" (bit 3) is set.

### Condition work

The search prepares one state per alias: the condition list, the four "Allow" flags, and the quest
and its story event data as condition parameters. For each candidate it only sets the candidate as
the subject and runs the whole list. The list stops at its first false AND block
([conditions](../scripting/conditions.md#or-grouping)), so a failing condition placed first is
cheap. A condition that does not depend on the candidate, such as a global, a quest stage, or a
run-on of the player, is not checked once before the loop: it runs again for each candidate. A
reference's location and its parent locations are worked out again for each condition call; nothing
is cached for the search.

The game keeps one search result in a narrow case. When a quest has two or more Find Matching
Reference aliases with the same condition list, a fill with a time budget keeps the candidate
list of the first search, and a later alias with the same list reuses it. The list is dropped at
the end of the quest's fill. The start-game pass and the pass after a load have no time budget,
so they never use it.

A fill with a time budget checks it after each alias, and after every 5 candidates of a search.
When the budget runs out, the fill goes on in the next frame from the same candidate.

A specific reference or a unique actor fill does not need the reference to be loaded. The alias
conditions still run on it.

## Dead and disabled outside the loaded area

A reference in the loaded area, and a persistent reference in a cell that is not loaded, both
answer from their own state: the actor's dead state and the reference's disabled flag, as the
save restored them. The conditions run on the real reference.

A reference that a location stores for a cell that is not loaded (step 3) has no state in
memory. The game checks it from saved data before the conditions, without loading the cell:

- **Dead:** the candidate counts as dead when the dead count of its base actor is not 0, the number
  `GetDeadCount` reports. So once one actor of that base has died, every stored reference of that
  base counts as dead.
- **Disabled:** the first of these that has an answer decides
  ([locations](../formats/locations.md#enable-state-of-a-reference-that-is-not-loaded)):
  1. The enable parent (`LCEP`, `ACEP`). The entry follows the state of the parent, or the opposite
     when the flag is set. A parent that is not in memory gives "not disabled".
  2. The state that the save has for that reference.
  3. The start-disabled lists (`LCID`, `ACID`).

Its conditions then run on a blank stand-in actor. The game uses one for all candidates, and gives
it the base, the form ID, and the editor location of each. Its current location is the location that
is searched. It has no cell and no worldspace, and its position is 0, 0, 0.

| Condition | Answer on the stand-in |
| --- | --- |
| `GetIsID` | Correct, by the base |
| `GetInCurrentLoc` | 1 for the searched location and each of its parents, else 0 |
| `GetInWorldspace` | 0 |
| `GetDead`, `GetDisabled` | 0 |
| `GetDistance` | The distance from the target to 0, 0, 0. There is no test for the same space, so the number has no meaning |

## Order of the tests

| Fill | Order |
| --- | --- |
| Find Matching Reference, steps 1 and 2, and near alias | Conditions, reserved, dead, disabled, destroyed |
| Find Matching Reference, step 3 | Dead by the death count, disabled, reserved, conditions. No destroyed test, and no respawn rule |
| Location Alias Reference | Conditions once. Then each entry: reserved, dead by the saved state, disabled, destroyed. Then the random pick |
| Unique Actor in memory | Conditions, deleted, dead, disabled, reserved |
| Unique Actor not in memory | Conditions, dead by the death count, disabled, reserved |
| Specific Reference | Conditions. With "Allow Reserved" it then passes. Else reserved, then deleted |

The tests change nothing, so the order does not change the pick. It only decides whether the
conditions run for a candidate that is refused. The reserved rule never refuses the player.

## An actor that is due to respawn

A dead candidate of a Find Matching Reference in memory passes without "Allow Dead", and a deleted
Specific Reference passes, when all of these hold:

- The reference was not made during play, and its winning record does not have the "deleted" flag.
- Its base has the "Respawn" flag.
- It is not at the High [process level](../ai/ai-process-levels.md). Its cell can be loaded.
- Its encounter zone does not have "never resets". The zone is its own, else that of the cell, else
  that of the worldspace.
- More than `iHoursToRespawnCell` (240) game hours have passed since its stored hour. When its
  editor location is cleared, the limit is `iHoursToRespawnCellCleared` (720). The stored hour is the
  last time it left the High level or its cell unloaded. An actor for which neither happened, or that
  had a full reset, passes this test at once.

Essential, protected, and Start Dead are not tested. So an alias can take a dead actor that the
[timed respawn](../actors/timed-respawn.md) does not bring back.

A Location Alias Reference has its own form of the rule for an entry with a saved dead mark. It never
tests the "Respawn" flag. For an actor in memory the zone and time tests are the same. For one that
is not in memory, the hour comes from the saved dead mark and the limit is always 720 hours. Such an
actor never passes when its zone had "never resets" at the time the hour was stored.

Example: a bandit dies and the player leaves. 200 hours later the alias refuses it. After 250 hours
it takes the bandit, unless the camp is cleared; then it takes it after 720 hours.

## Flags by fill type

| Fill | "Allow Dead", "Allow Disabled" | "Allow Reserved" | "Allow Destroyed" | Reuse rule | Condition subject |
| --- | --- | --- | --- | --- | --- |
| Find Matching Reference | Apply | Applies | Applies | Yes | The candidate |
| Near alias | Apply | Applies | Applies | Yes | The candidate |
| Location Alias Reference | Apply | Applies | Applies | Yes | The player |
| Specific Reference | Do not apply | Applies | Does not apply | No | The reference |
| Unique Actor | Apply; an actor not in memory is checked by the step 3 rules | Applies | Does not apply to an actor in memory | No | The player |
| From Event | Do not apply | Applies | Does not apply | No | The reference |
| External Alias | Do not apply | Does not apply | Does not apply | No | The reference |
| Create Reference | Do not apply | Does not apply | Does not apply | No | The player |

The rest of each fill type is on [alias fills](alias-fills.md).

## Near alias

A candidate is a reference whose linked reference (`XLKR`) without a keyword is the near alias's
reference. Only type 0 (`ALNT`, "Linked Ref Child") works, and any other value finds nothing. The
player and deleted references are never taken.

There is no rule for the loaded area, and "Closest" is ignored: the pick is random. When the near
alias is empty, or its reference is not loaded yet, this alias stays empty. A required one stops the
start.

`Skyrim.esm` has 12,891 aliases across 1,607 quests. 5,591 fill: 2,688 specific references,
162 direct locations, and 2,741 unique actors.
