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

"Equal to" and "not equal to" have no tolerance. The function's answer is cut to a 32-bit float and
then compared exactly. Operators 6 and 7 are always true, as long as the function can answer.

With the use-global flag (`0x04`), the comparison value is a `GLOB` FormID.

## OR grouping

The Creation Kit wiki Conditions page says the OR flag replaces the operator *between*
condition N and condition N+1. Two results follow:

- OR-joined conditions form one block, and blocks join with AND. So OR binds tighter than
  AND. The wiki's example `A AND B OR C AND D` means `(A AND (B OR C) AND D)`.
- An OR flag on the last condition does nothing. The block ends with the list.

An empty list is true: a record without conditions always applies.

A list stops at its first false AND block. Inside an OR block the game stops at the first true
condition, skips the rest of the block, and goes on after it. A condition that is skipped does not
run, so it draws no random number.

## When a function cannot answer

A condition is false, whatever its operator, in three cases:

- The function number has no condition form.
- The function needs a reference and the run-on gives none. So "`GetDead` equals 0" on an empty
  quest alias is false ([no object at all](condition-functions-unloaded.md#no-object-at-all)).
- The function reports a failure. These do: `GetVATSValue` with no kill camera running,
  `GetCurrentCastingType` and `GetCurrentDeliveryType` with an empty source or a source above 3, and
  `GetWindSpeed` when there is no sky.

A reference of the wrong kind is no failure. A function that gets one mostly answers 0, and the 0 is
compared as normal, so "equal to 0" is true. Weather, time, global, quest, and player-faction
functions need no reference, and they still answer when the run-on gives nothing.

## Run-on resolution

The run-on type picks the object that the function runs on.

### The other reference

Besides the object it runs on, an evaluation settles one "other"
reference from the run-on type:

| Run on | The other reference |
| --- | --- |
| Subject | The target of the context |
| Target | The subject of the context |
| Reference | The target of the context |
| Combat target | The subject of the context |
| Linked reference, quest alias, package data, event data | None |

The swap flag swaps the two when both exist. A function whose parameter 1 is a reference uses the
other reference when that parameter is null. Parameter 2 never does. The rule is off when the
condition has the use-aliases or the use-pack-data flag. With the use-aliases flag, an empty alias
makes the parameter "no reference", which does not make the condition false by itself. This needs a
quest in the evaluation. Without one the alias number stays, and only number 0 means "no reference".
A function that needs a reference and finds
none makes the condition false, for every operator.

Example: a condition of a [magic effect](../magic/active-effects.md#conditions) runs on the actor
that gets the effect, and its target is the caster. So `GetDistance` with an empty parameter measures
the way to the caster. A spell from a trap has no caster, so the same condition is false.

Example: `GetTargetHeight` with a null parameter, run on the subject of an attack idle, measures
the attack's target. `GetDistance`, `GetLineOfSight`, `GetInSameCell`, `GetHeadingAngle`,
`GetRelativeAngle`, `GetWithinDistance`, `ShouldAttackKill`, `IsHostileToActor`,
`GetVATSRightTargetVisible`, and `GetVATSLeftTargetVisible` follow the same rule.
