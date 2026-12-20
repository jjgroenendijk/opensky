---
type: Subsystem
title: Quest state
description: How OpenSky stores the runtime state of a quest - the component, baselines, the mutation rules, the start over two script steps, and how aliases are filled and read.
tags: [engine, quests, aliases, runtime-state, conditions, papyrus]
---

# Quest state

The game's quest rules are on [the Skyrim page](../../skyrim/quests/state.md).

The [world state store](../saves/runtime-state.md) does not mind: state is keyed by the record's
`ReferenceKey`, as [global variables](../scripting/global-variables.md) are, so the journal,
snapshot order, and save all apply.

## The component

The quest component holds the running, completed, and failed flags, the set of stages ever reached,
the journal's newest log entry (a stage and the items of it that passed), and a table of objective
states (displayed, completed, failed). Its initializer enforces two rules, so
two stores with the same state snapshot and save the same way:

- Reached stages are sorted, with no duplicates.
- Objectives are sorted by index, one entry each, and never an entry with all three flags false.
  That is an objective nothing touched, and storing it would make two equal worlds compare unequal.

Like inventory, it is a full override. An untouched quest has no component, and the first change
copies its baseline in. Quest state is saved in the `QSTS` chunk, and the log entry in the
`QJLG` chunk beside it.

## Baselines

One thing comes from plugin data: a quest with the `DNAM` start game enabled flag reports running
without being touched, and stays clean while it does. The completed and failed bits in the same
field describe the quest's design, not a session, so a new game starts every quest not completed.

Quest scripts and stage fragments are on the
[Papyrus quest scripts](../scripting/papyrus-quests.md) page.

## Changing a quest

| Operation | Effect | Refused when |
| --- | --- | --- |
| Start, stop | Moves the running flag only. Stopping keeps stages and the completed flag | Unknown quest |
| Complete | Sets completed, and leaves the quest running | Also: quest not running |
| Set stage | Starts a stopped quest, records the stage, applies its items the first time, then a shut-down stage stops it | Also: unknown stage, alias fill refused |
| Set objective displayed | Sets the flag. Showing one starts a stopped quest | Also: unknown objective |
| Set objective completed, failed | Sets one flag | Also: unknown objective, quest not running |
| Fail all objectives | Fails every shown objective, completed ones too | Also: quest not running |
| Reset | Drops the runtime state, so the quest derives from plugin data again | Never. Returns false if clean |

A refusal writes nothing. Each is a caller bug that a silent no-op would hide inside a quest that
never moves on.

Stage flags are plain
record data, and a stage index may repeat within a `QUST`, so the flags of every matching stage are
combined.

## Starting a quest

OpenSky queues a start that a script asks for, and runs it over two script steps. The first
step after the call fills the aliases and resets the quest. The next step attaches the scripts,
runs the start-up stages, and reports the quest as running once their fragments have finished.

The save keeps the story manager queue with its waiting starts, the quests in start-up, running,
and stopping, and the start-up fragments still to run. The Papyrus save keeps which scripts wait
for which start or stage. So a save made before the queue reached a request still starts the
quest after a load, and the waiting script still gets its answer.

Without a condition evaluator, such as in a unit test, the items with no conditions apply, or the
first item when all have conditions.

Readers use a quest seam shaped like the global one: the session override wins, the baseline is
next, and no answer means the form ID names no quest. It can be built from the live store or from a
snapshot. Four `CTDA` functions read it ([conditions](../scripting/condition-records.md)). A quest
parameter naming no quest is a failure with its own tally bucket.

## Aliases

The alias table is its own component, keyed like the quest. It is separate because the lifetimes
differ: stage and objective state survives a stop, and the alias table is cleared by one. Fills are
sorted by alias ID, one each. Reference fills and location fills are separate lists, because a
location is a base record, not a placed reference. Reference fills store a `ReferenceKey`, and
location fills a resolved form ID. Neither stores a raw form ID. Reference fills are saved in `QALS`
and location fills in `QLOC`.

## When aliases fill

OpenSky keeps the result of each run's fill, empty or failed, until the quest stops or the
store is restored. A later fill call in the same run answers from it without a search.
Attaching the scripts fills only a quest that runs from its Start Game Enabled flag and has no
stored state yet; a started or saved quest keeps the fills it has.

## What does not fill yet

A quest started any other way than by the story manager has no event, so a From Event alias is
counted and left empty.

For a Unique Actor base the lists miss, OpenSky takes the one placed actor of that base in the
persistent cell children of the load order. `Ralof` and `Hadvar` each have exactly one, in the
`Tamriel` persistent cell. A base placed more than once takes its one actor that starts enabled. A
base with no persistent actor takes its one loaded actor: `Madesi` stands at his Riften market stall
as a temporary reference, so only the loaded cell knows him. An unimplemented fill type never fails
a quest start.

OpenSky creates at: the new reference is a spawn where the anchor
alias's reference stands, loaded or not, so the save keeps it and a cell build places it. A
spawn whose base is an `NPC_` builds as an actor with its cell's `ACHR`s. The reference is made
only after the pass allows the start, so a refused start leaves nothing in the world.

OpenSky reads the other quest's alias
table when it runs.

## Who reads aliases

An alias seam over the plugin index and the session's tables answers by alias number and by name,
from the live store or a snapshot. A script property and a quest alias run-on carry a number. A
`CIS1` or `CIS2` condition override carries a name.

- Conditions: run-on 5 (quest alias) takes its alias number from `CTDA` parameter 3 and its quest
  from the list's owner. A `CIS1` or `CIS2` name resolves for a filled alias and stays unresolved
  for an empty one ([condition evaluation](../scripting/conditions.md)).
- Script properties: an alias-typed `VMAD` property binds to the filled reference. An empty one
  keeps the compiler default and is counted.
- Alias scripts: the alias script sections of the `QUST` `VMAD` start on the reference in their
  alias and end with the quest ([Papyrus quest scripts](../scripting/papyrus-quests.md)).
