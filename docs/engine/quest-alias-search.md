---
type: Subsystem
title: Quest alias search
description: How the game fills a Find Matching Reference alias - the search steps and their
  order, the candidate tests, the pick, the condition work per candidate, the rules for
  references outside the loaded area, and the flags each fill type obeys.
tags: [engine, quests, aliases, conditions]
---

# Quest alias search

This page belongs to [quest state](quest-state.md), which says when aliases fill and which fill
types OpenSky does.

## Find Matching Reference

An alias with no fill subrecord but with match conditions, or with a near alias (`ALNA`), is a
Find Matching Reference fill ([Quest Alias Tab](https://ck.uesp.net/wiki/Quest_Alias_Tab)). Each
candidate runs the alias's match conditions with the candidate as subject, the quest as the
alias quest, and the aliases filled so far. A dead candidate needs "Allow Dead" (`FNAM` bit 4),
and a disabled one "Allow Disabled" (bit 7). A destroyed candidate needs "Allow Destroyed". Most
likely it is a reference with the destroyed mark that `SetDestroyed` sets and `GetDestroyed`
reads; its health and its destruction stage are not read. A candidate that another quest's alias
reserves needs "Allow Reserved". A reference another alias of
the quest holds needs "Allow Reuse in Quest". "Closest" (bit 13) takes the candidate nearest the
player; otherwise a random match fills the alias. The conditions run first, then these flag
checks. A deleted reference and the player are never candidates.

A dead actor whose base has "Respawn" set and whose cell is due to reset still passes without
"Allow Dead".

The game searches in three steps. Every step that applies runs, and the candidates of all
steps go into one list:

1. The loaded area. In an interior, that cell. In an exterior, each attached cell of the loaded
   grid in grid index order (columns, then rows, not by distance), then the current
   worldspace's persistent cell if it is attached.
2. Unless "In Loaded Area" (bit 5) is set: every interior cell in memory, in data order, then
   every worldspace in data order. A worldspace gives its list of references first, then its
   persistent references by cell coordinate, x outer and y inner.
3. Unless "In Loaded Area" is set: the references each `LCTN` stores for its cells that are not
   loaded. A pick from this step creates the actor at its stored place.

Inside a cell, references come in storage order. The list has no duplicate check, so a
reference that two steps see, such as a persistent reference in the loaded exterior, is in the
list twice and has twice the chance in a random pick.

Each candidate is tested in this order: the player, a deleted reference, and an empty entry are
skipped; the conditions run; then the reserved, dead, disabled, and destroyed rules refuse it
unless the alias allows it.

"Closest" (bit 13) takes the candidate with the smallest distance to the player among the
step 1 and step 2 candidates. A step 3 candidate has no place to measure, so it is never the
closest. On a tie, the candidate found first wins. Without "Closest", the pick is a uniform
random index over the whole list. A pick that another alias of the quest holds is dropped, and
the pick is made again, unless "Allow Reuse in Quest" (bit 3) is set.

### Condition work

The search prepares one state per alias: the condition list, the four "Allow" flags, and the
quest and its story event data as condition parameters. For each candidate it only sets the
candidate as the subject and runs the whole list. The list stops at its first false AND block
([conditions](conditions.md#or-grouping)), so a failing condition placed first is cheap. A
condition that does not depend on the candidate, such as a global, a quest stage, or a run-on of
the player, is not checked once before the loop: it runs again for each candidate. A
reference's location and its parent locations are worked out again for each condition call;
nothing is cached for the search.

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

- **Dead:** the candidate counts as dead when the dead count of its base actor is above 0, the
  number `GetDeadCount` reports. So once one actor of that base has died, every stored reference
  of that base counts as dead.
- **Disabled:** the answer comes from the location records, not from the reference's own
  record ([locations](../formats/locations.md#enable-state-of-a-reference-that-is-not-loaded)).

Its conditions then run on a blank stand-in actor with the candidate's base, form ID, and cell,
and nothing else. `GetDead` and `GetDisabled` answer false on it, `GetIsID` answers correctly,
and `GetDistance` is not reliable, because the stand-in has no position.

## Flags by fill type

| Fill | "Allow Dead", "Allow Disabled" | "Allow Reserved", "Allow Destroyed" | Condition subject |
| --- | --- | --- | --- |
| Find Matching Reference | Apply | Apply | The candidate |
| Specific Reference | Do not apply: a dead or disabled reference fills | "Allow Reserved" applies; a deleted reference fails | The reference |
| Unique Actor | Apply; an actor not in memory is checked by the step 3 rules | Apply | The player |
| Create Reference | | | The player |

A near alias with type 0 ("Linked Ref Child") narrows the candidates to the references whose
untagged linked ref (`XLKR`) is the near alias's reference.

OpenSky runs steps 1 and 2. For step 2 it reads every persistent `REFR` and `ACHR` of the load
order once, at load, because an alias can only hold a persistent reference. The searched part of
that list is built once per session. The matches of both steps go into one list, as in the
game. A persistent reference in the loaded area keeps the answer its live state gave in step 1,
and is listed again in step 2 only when it matched. The references of step 3 are persistent too,
so step 2 already holds them. A candidate outside the loaded area answers from the saved state:
it is disabled as the location lists say, or by its saved enable state,
and dead when the save marks it dead. One with a location ref type also counts as dead once an
actor of its base has died. Its conditions run on the persistent record, not on a blank
stand-in. A miss fails a required alias once every step that applies has run.

A "find matching reference from event" fill also runs the match conditions on the event's
reference, and a reference that fails them does not fill the alias.

Refusing a start because of a gap in OpenSky would present an engine gap as game behaviour.
Only a fill that searched the place the game searches and found nothing fails a required
alias.

The reuse rule refuses the fill, not the start. The page says the rule "is not required for all fill
types" and names one exception, so which types it covers is not documented. Failing the start would
refuse thirteen quests `Skyrim.esm` ships that way.

Also not done:

- Near alias types other than "Linked Ref Child".

`Skyrim.esm` has 12,891 aliases across 1,607 quests. 5,591 fill: 2,688 specific references,
162 direct locations, and 2,741 unique actors. No quest is blocked from starting. The largest
gaps are Location Alias Reference (2,036, 15.8%), From Event (1,771, 13.7%), and aliases with no
fill subrecord at all (1,678, 13.0%).
