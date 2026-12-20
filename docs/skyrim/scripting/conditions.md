---
type: Game Behaviour
title: Condition evaluation
description: How the game answers a CTDA condition list - comparison, OR grouping, the other reference, and which functions the vanilla plugins use.
tags: [engine, conditions, runtime]
---

# Condition evaluation

How the game answers "is this condition list true right now?". The
`CTDA` layout is on [conditions](../formats/conditions.md). The functions and their special
cases are on [condition functions](condition-functions.md).

## Comparing one condition

A condition tests `functionReturn <operator> comparisonValue`. Both sides are `Float`.

Neither UESP nor the Creation Kit wiki gives a tolerance for "equal to" or "not equal to".

With the use-global flag (`0x04`), the comparison value is a `GLOB` FormID.

## OR grouping

The Creation Kit wiki Conditions page says the OR flag replaces the operator *between*
condition N and condition N+1. Two results follow:

- OR-joined conditions form one block, and blocks join with AND. So OR binds tighter than
  AND. The wiki's example `A AND B OR C AND D` means `(A AND (B OR C) AND D)`.
- An OR flag on the last condition has no next operator to replace. The rule does not cover
  this case.

An empty list is true: a record without conditions always applies.

A list stops at its first false AND block, as the game's does. The later conditions do not
run, so they add nothing to the tally and draw no random number. Whether the game stops inside
an OR block once one condition is true is not known.

## Run-on resolution

The run-on type picks the object that the function runs on.

### The other reference

Read from the game program. Besides the object it runs on, an evaluation settles one "other"
reference from the run-on type:

| Run on | The other reference |
| --- | --- |
| Subject | The target of the context |
| Target | The subject of the context |
| Reference | The target of the context |
| Combat target | The subject of the context |
| Linked reference, quest alias, package data, event data | None |

The swap flag swaps the two when both exist. A function whose parameter 1 is a reference uses
the other reference when that parameter is null. Parameter 2 never does. The rule is off when
the condition has the use-aliases or the use-pack-data flag. A function that needs a reference
and finds none answers false.

Example: `GetTargetHeight` with a null parameter, run on the subject of an attack idle, measures
the attack's target. `GetDistance`, `GetLineOfSight`, `GetInSameCell`, `GetHeadingAngle`,
`GetRelativeAngle`, `GetWithinDistance`, `ShouldAttackKill`, and `IsHostileToActor` follow the
same rule.

## Measured demand

The whole active load order has 118,494 conditions using 258 function indices. Two families show the
spread:

| family | functions | conditions |
| --- | --- | --- |
| keyword, form list, location | 14 | 7,354 |
| magic | 8 | 618 |

`GetIsID` alone is 22.9% of all conditions in `Skyrim.esm`, and `GetStage` and
`GetStageDone` are another 14.6%. Magic functions are many but rarely used, because vanilla
gates magic mostly through perks and equipment. `GetEquippedItemType` (stored 597, 785
conditions) looks like a magic function because its parameter is a casting source. It
reports the item type in a hand, so it belongs with equipment.
