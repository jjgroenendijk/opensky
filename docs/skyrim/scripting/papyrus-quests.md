---
type: Game Behaviour
title: Papyrus quest scripts
description: Where the game's quest scripts exist, how stage fragments belong to log entries, and when
  a stage runs its fragments again.
tags: [engine, papyrus, quests, aliases]
---

# Papyrus quest scripts

## Instances

A quest's scripts exist whether the quest runs or not, so any script can read a stopped quest's
properties. Source: the Creation Kit wiki page "OnInit", which says a quest script initializes when
the game first loads.

`OnInit` runs for the quest and all its aliases when the game first sets up its scripts. It runs
again at each start, unless the quest is "Run Once". At such a start, every script of the quest and
of each alias, filled or empty, is reset: its variables go back to their first values, its
properties to the values of the record, and its state to the auto state. `OnInit` follows, and then
the `OnStory` event of a quest that a story event started. The reset of a script waits until no
function runs on it.

- A start-game quest gets `OnInit` twice: once when the data loads and once from its start
  ([new game order](script-lifetime.md#the-order-in-a-new-game)).
- A "Run Once" quest is not reset at its start, so its `OnInit` runs only the first time.

### After a stop

The scripts of a stopped quest and of its aliases stay, with their variables, state, and properties.
Other scripts can still read them. The variables are reset at the next start, not at the stop.

At the end of the [stop](../quests/start-and-stop.md#stopping-a-quest), the registrations of the
quest and of every alias end: real-time and game-time updates, line of sight, sleep, tracked stats,
inventory event filters, and animation events. A script inside `Utility.Wait` is not cancelled. It
goes on when its time is over.

## Stage fragments

The Creation Kit compiles each stage fragment into a numbered function on the generated script. The
`VMAD` tail's fragment table is the only record of which stage each function belongs to
([VMAD](../formats/vmad.md)).

Each fragment belongs to one log entry (item) of its stage. "The script fragments will be run for
all entries where the conditions pass" ([Quest Stages
Tab](https://ck.uesp.net/wiki/Quest_Stages_Tab)), with the player as Subject. For example, `MQ101`
stage 0 has five entries keyed on one global's value; value 0 is the normal start, and the others
are debug starts, so one passes.

Several scripts on one quest each have their own variables, state, and lock, and the script objects
of one quest are equal when a script compares them ([instances](papyrus-vm.md#instances)).

`SetStage` works in this order:

1. When the quest does not run, the game starts it first. It answers `false` at once on a "Run
   Once" quest that has run, and on a quest with an `ENAM`. A fragment that a stop waits for must
   not do this on its own quest, because [the call never
   returns](../quests/start-and-stop.md#calls-while-a-quest-is-stopping).
2. The stage is marked done. The current stage rises when the new one is higher.
3. The log entries are handled in record order. For each entry whose conditions pass, the game sets
   the complete or fail mark, writes the journal text, asks for the next quest, and queues the
   fragment.
4. `SetStage` returns `true` when every entry has finished. An entry with failed conditions, or
   without a fragment, is finished at once.

`SetStage` gives up the caller's lock while it waits, so a fragment runs also when the caller is a
script of the same quest. All stage fragments of a quest are in one script and share its lock. They
start in record order. The second one starts when the first ends, or when the first gives up the
lock in a wait or a call to another object. So fragments of one stage can overlap.

A `SetStage` inside a fragment returns after its own fragments end. So the outer `SetStage` returns
after both.

- `SetStage` is latent: it returns once the fragments the call queued have run
  ([SetCurrentStageID - Quest](https://ck.uesp.net/wiki/SetCurrentStageID_-_Quest)).
- A fragment runs on the change into a stage. Setting a stage already reached runs nothing,
  unless the quest has the "Allow Repeated Stages" flag (`DNAM` `0x08`): then each `SetStage`
  runs the stage's items again ([Quest Data Tab](https://ck.uesp.net/wiki/Quest_Data_Tab)).
- Setting a shut-down stage does not stop the quest ([stage
  flags](../quests/flags.md#stage-flags)).
- The calls that return `false` are on [what a call
  answers](../quests/start-and-stop.md#what-a-call-answers).

## Aliases and tracking

`Quest.GetAlias(id)` gives the alias object of a reference or a location alias, also when the alias
is empty. An unknown ID gives `None`. `Quest.pex` declares `Reset`, `IsStopping`, and `GetAlias`,
and no `GetAliasedRef`. No script in the install calls `GetAlias` or `IsStopping`.

`Quest.SetActive` sets or clears the quest's [tracked flag](../quests/tracking.md#a-quests-own-flag)
and nothing else.
