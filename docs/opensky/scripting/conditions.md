---
type: Subsystem
title: Condition evaluation
description: How OpenSky answers a CTDA condition list - comparison, OR grouping, run-on resolution, the evaluation context, and the failure tally.
tags: [engine, conditions, runtime]
---

# Condition evaluation

The game's rules are on [the Skyrim page](../../skyrim/scripting/conditions.md).
This page explains how OpenSky answers "is this condition list true right now?". The
`CTDA` layout is on [conditions](condition-records.md). The functions and their special
cases are on [condition functions](condition-functions.md).

The evaluator lives in `src/Sources/OpenSkyConditions/`, not beside the decoder. It needs runtime
state that a format parser must never touch: globals, the game clock, and the runtime
reference index ([runtime state](../saves/runtime-state.md)).

## Comparing one condition

Equality is exact. A tolerance that nobody documented would be a hidden difference from the
game, so OpenSky compares directly. The operators 6 and 7 always hold.

If no plugin
defines the global, the condition fails as `unresolvedGlobal`. It does not compare against
zero, because zero is a real value that a mod can test for.

## OR grouping

OpenSky ends the block of a last OR flag with the list.

## Run-on resolution

The run-on type picks the object that the function runs on.

- Subject and target come from the context. Reference looks up the FormID at offset 24 in
  the runtime reference index. The swap flag (`0x10`) applies here.
- Quest alias (5): the alias index is parameter 3 at offset 28. A `CTDA` never names the
  quest. The quest is the record the condition came from, so the context carries it. A list
  that belongs to no quest (for example a `MUST` record) has no alias table, and every
  alias lookup fails.
- Combat target (3): the combat target of the actor the condition runs on. The player
  fights the nearest hostile living actor, and every hostile living actor fights the player.
  A dead actor fights nobody.
- Event data (7): the reference member of the story-manager event that parameter 3 names, such as
  `R1` ([story manager](../../skyrim/quests/story-manager.md#event-data)). Outside a walk there is
  no event, and the lookup fails as `unresolvedReference`.
- Linked reference (4): the reference the subject links to without a keyword. The link of an object
  that a quest alias created takes the place of its `XLKR`.
- Package data and unknown values fail as `unsupportedRunOn`. That means a
  missing subsystem.
- A supported run-on that names nothing the context can give — no subject, an unknown key,
  or an empty alias — fails as `unresolvedReference`. That means the caller gave a weak
  context.

### The other reference

Resolution is lazy. A function asks for a reference only when it needs one. So
`GetCurrentTime` works with no subject at all.

Resolution has two steps. The first step finds the world identity (`ReferenceKey`). The
second step finds the record behind it. `GetIsID` compares base forms, so it needs both.
Actor functions need only the first. The player has a `ReferenceKey` but no plugin record,
so actor conditions about the player still work.

## The evaluation context

`ConditionContext` is a value type. It holds read-only snapshots: globals, quests, quest
aliases, actor state, enable state, the clock, the runtime reference index, subject and
target, a random source, and the snapshots for data, magic, factions, crime, perks,
detection, and dialogue. A caller off the main actor builds its own context from a snapshot.

A live context holds more than twenty such snapshots, and one condition list reads few of
them. A scene phase that tests a quest stage needs no actor state, inventory, or package state.
So the live context stores most snapshots as deferred: a snapshot is built when a condition
first reads it, and then kept. Copies of the context share the built snapshot. The globals,
the quests and aliases, detection, the clock, and the reference index are still built with the
context, because a run-on or almost every list needs them.

A deferred snapshot is read at its first use, not when the context was made. So a condition
sees a value that changed earlier in the same frame. The build runs on the main actor: only
main-actor code may read a live context. A context built from plain values, as a test or a
caller off the main actor builds it, holds no deferred snapshot.

During play, the data snapshot carries the keyword, form list, and location stores, and
each resident reference's current location: the location of the cell that holds it
([cell link](../world/locations.md#cell-link)). The stores are read in the load-order
FormID space. Each evaluator first translates a record's FormIDs into that space. A condition list
remembers the translation of the plugin that wrote it, so a caller that gets only the list, such as
a spell hit, needs no plugin name.

`ConditionRandom` is a SplitMix64 value type. The engine seeds it once per session. The same
seed gives the same draws.

## Failures and the tally

The evaluator never throws. A condition it cannot answer is false and carries a
`ConditionFailure` that says why: `unknownFunction`, `unresolvedGlobal`, `unresolvedQuest`,
`unsupportedRunOn`, `unresolvedReference`, `unresolvedParameter`, or one
of the `unavailable...` cases for a missing snapshot (clock, actor state, detection,
dialogue, data, magic, perks, crime, factions).

Some choices keep two different answers apart:

- A `QUST` parameter that names no quest is `unresolvedQuest`, not a stopped quest at stage
  zero. "This quest does not exist" and "this quest has not started" are different.
- `unresolvedParameter` means a `CIS1`/`CIS2` alias name that matches no filled alias, or an
  actor value that OpenSky does not store.
- `ConditionOutcome` has `isTrue` and `isConclusive`. `isConclusive` is true only when the
  answer came from real evaluation.

Every failure also goes into `ConditionTally`. The tally answers "which condition functions
does OpenSky still need, and how often are they used?". It follows `AS2Tally` in the
[ActionScript 2 runtime](../ui/as2-runtime.md). Each name table stops at 64 names, but the
totals keep counting.

An unknown function is a counted false, not an error. So adding a function never changes
code that already works.

Counting how
often each index appears decides which functions to add next.

A full sweep writes every tally bucket to `.logs/condition-sweep.log`. That file is
gitignored because it comes from the user's own plugins.
