---
type: Game Behaviour
title: Quest state
description: Running and completed flags, reached stages and objectives with their cited rules, how a quest starts, and how reference and location aliases are filled, cleared, and read.
tags: [engine, quests, aliases, runtime-state, conditions, papyrus]
---

# Quest state

A quest is a `QUST` base record, not a placed reference. Quest changes never belong to a cell,
because a quest is in none. The records are on the [quests](../formats/quest-records.md) page.

## Rules

Every rule is from the Creation Kit wiki.

- The current stage is the highest reached, not the last set. `GetCurrentStageID` "obtains the
  highest completed stage in this quest". The `GetStage` condition shows the same: with stages 10,
  30, and 75 reached it returns 75 "even when stage 30 is completed after stage 75".
- A stage is done only if it was visited. After setting 0, 40, 20, and 60, `IsStageDone` "returns
  false for stages 10, 30 and 50 ... because these stages have not yet been visited". So reached
  stages are a set, not a high-water mark.
- Setting a stage already reached changes nothing. Setting a lower stage later leaves the current
  stage as it was, and makes the lower stage report done.
- Completing does not stop. `CompleteQuest()` "flags this quest as completed" and says nothing about
  running. A quest is usually stopped afterwards by a shut-down stage.
- The three objective flags are independent. `SetObjectiveDisplayed`, `SetObjectiveCompleted`, and
  `SetObjectiveFailed` each take their own Bool, and none clears another.

Skyrim starts quests through story manager events
(the `QUST` `ENAM` event and the `SMEN`, `SMQN`, and `SMBN` node tree), through the seven-day
repopulation timer, and through dialogue.

Setting a stage on a stopped quest starts it, as the [Quest Stages
Tab](https://ck.uesp.net/wiki/Quest_Stages_Tab) says of setting a stage.

## Starting a quest

A quest start from a script does not happen inside the call. `Start()`, `SetStage()` on a
stopped quest, and showing an objective of a stopped quest each put a start request into the
[story manager](story-manager.md)'s queue as a `QSTR` event, and the script waits. The
queue runs once per frame, oldest first, with a small time budget per frame. During a cell
change or a loading move it runs with no budget. A fill that waits for a later frame at that
moment is thrown away: its aliases are cleared and its search starts again.

```mermaid
stateDiagram-v2
    [*] --> Stopped
    Stopped --> Queued: Start, SetStage, or objective shown
    Queued --> Filling: the queue reaches the request
    Filling --> Filling: time budget used up, go on next frame
    Filling --> Stopped: a required alias does not fill
    Filling --> Preparing: every alias filled, quest reset
    Preparing --> StartUp: alias references ready
    StartUp --> Running: every start-up stage fragment finished
    Running --> Stopping: Stop or a shut-down stage
    Stopping --> Stopped: every shut-down stage fragment finished
```

- **Queued.** The request lives only in the queue; the quest is unchanged. `IsRunning()` and
  `IsStarting()` are false, `IsStopped()` is true, and `GetStage()` and `IsStageDone()` still
  answer from the last run, or 0 and false for a quest that never ran.
- **Filling.** The aliases fill in list order. The time budget is checked between aliases and
  every 5 candidates of a Find Matching Reference search. When it runs out, the fill goes on
  from the same alias in a later frame. Only one quest at a time waits like this. A failure
  clears the aliases, and every waiting script gets `false`.
- **Reset.** After the last alias fills, the quest is reset: stages not done, current stage 0,
  objectives reset, and the completed, failed, and "start shown" marks cleared. "Start shown" is
  set when an objective first shows, with the started notice (not for a miscellaneous quest); so a
  restart shows it again. A quest resets when it starts, not when it stops; `IsStarting()` is true.
- **Preparing.** Alias references are made ready, also in unloaded cells, then "Create Reference"
  aliases are created; one with "Initially Disabled" stays disabled ([quest flags](flags.md)).
  Alias scripts then bind to their references. This usually ends on a later frame.
- **Start-up.** On the next quest update, the quest and alias scripts reset and `OnInit` runs.
  Next, a quest the story manager started gets its `OnStory` event; a quest started by a script
  gets none. Then every stage flagged "Start Up Stage" runs and is marked done at once, and the
  current stage becomes the highest of them. Stage 0 runs only when it has this flag.
- **Running.** Once every start-up fragment has finished, `IsRunning()` becomes true, and every
  waiting `Start()` returns `true`. With no start-up fragments, start-up and running come in
  the same update. `Start()` does not wait for `OnInit` to finish.

So a start takes at least two frames.

What a call answers:

| Call | Answer |
| --- | --- |
| `Start()` on a running quest, or one in start-up | `true` at once; nothing is queued |
| `Start()` on a quest that is filling or preparing | Waits for the same start as the first caller |
| `Start()` on a "Run Once" quest that has run | `false` at once; nothing is queued. A quest counts as run once its aliases have filled and it runs |
| `Start()` on a quest with a story manager event (`QUST` `ENAM`) | `false` at once, with the log error "attempting to start event scoped quest outside of story manager". `SetStage()` on such a stopped quest does the same |
| `Start()` otherwise | Waits; `true` when the quest runs, `false` when a required alias does not fill. The quest's story manager conditions are not checked |
| `SetStage()` on a stopped quest | Queues the start; the log adds " (quest will be started first)". The stage is set when the quest runs, in the same frame, after the start-up stages. The call returns once that stage's fragments have finished, or `false` when the start fails |

`SetStage()` also answers `false` when the stage does not exist, when it is done and the quest
does not allow repeated stages, and when the stage has no log entries; the stage is still
marked done then.

A second `Start()` before the queue reaches the first queues a second request, which finds the
quest started and does nothing. Both scripts get the one result. `Stop()` on a quest that is not
yet running does nothing, so the queued start still runs. A quest stopped during start-up
releases its waiting scripts with `true`.

## Stage items

A stage holds items (log entries), each with conditions, text, and flags. "The script fragments will
be run for all entries where the conditions pass" (Quest Stages Tab). When a stage is first set:

- Every passing item's fragment runs ([Papyrus quests](../scripting/papyrus-quests.md)).
- The passing items with text become the journal's log entry. "Only the most recent log entry is
  displayed", so a later stage replaces it.
- A Complete Quest item completes the quest, and can start a
  [next quest](flags.md#next-quest).
- A Fail Quest item fails the quest and every shown objective, completed ones too, as
  [FailAllObjectives](https://ck.uesp.net/wiki/FailAllObjectives_-_Quest) does. The HUD shows
  "<quest> failed".

## Aliases

A quest points at the world through aliases, not form IDs. A reference alias is a numbered slot on
the `QUST` record, and dialogue, packages, journal text, and the quest's scripts point at the slot.

## When aliases fill

The Creation Kit's alias page (<https://ck.uesp.net/wiki/Alias>): "the aliases are not actually
'filled' until the quest starts running". So starting fills, stopping clears, and reset clears. A
start-up stage fills too, because it starts the quest. Starting a quest that already has a table
changes nothing, so a second `Start` never moves an alias a script is holding.

The game fills a quest's aliases once per start. Only a start, the start-game pass, the pass
after a load, and a console command run the fill. Attaching the quest and alias scripts,
`OnInit`, and the start-up stages only read the filled aliases. A fill call on a quest that has
any filled alias, or story event data, answers "success" at once and searches nothing. So an
optional alias that stayed empty stays empty while the quest runs, until a script forces it
(`ForceRefTo`) or a stop and a new start fill the table again. A load restores the fills from
the save, empty aliases included, and fills nothing for a quest the save holds.

The fill follows four rules from the same page:

- Order is the list order, not the fill type: "The list of aliases is an ordered list - when the
  quest starts, aliases are filled in order", and "dependencies can only be to aliases higher in the
  list".
- Optional decides whether an empty alias stops the start: "If unchecked, the quest will fail to
  start if it cannot fill this alias." The start then fails and writes nothing. The game stops
  at the first required alias that does not fill: the aliases after it are not tried, and the
  ones before it are cleared.
- An alias that another alias forces into is not searched itself. After the list, a required
  target fails the start unless an alias that forces into it was filled.
- Force Into Alias takes the last writer: "The last 'source' alias that is filled will be the one
  that determines the final value for the specified 'target' alias."
- One quest does not fill two aliases with the same reference: "Normally, the game will not fill two
  aliases on the same quest with the same reference". The flag that allows it is checked on the
  second alias.

## What an alias gives

A filled reference alias can give its reference factions, spells, keywords, and items. The Creation
Kit's alias tab page (<https://ck.uesp.net/wiki/Quest_Alias_Tab>) states each one:

- Factions (`ALFC`): "The aliased reference will be considered a member of the specified factions
  while in the alias." The faction goes when the reference leaves the alias: the alias is cleared,
  the quest stops, or the alias is forced to another reference. "The behavior is as though
  RemoveFromFaction is called on the reference as it is leaving the alias." The removal happens even
  when another filled alias gives the same faction to the same actor.
- Spells (`ALSP`): "added to the reference that fills the alias, and removed when the reference
  leaves the alias."
- Keywords (`KWDA`): "considered to have the specified keywords while in the alias."
- Items (`CNTO`): "added to the reference's inventory when the reference is placed into the alias."
  The page says nothing about taking them back, so they stay.
- Factions and packages on a reference that is not an actor are ignored.

A load restores the actor's factions, spells, and inventory from the save, so a load gives nothing
again.

Example: the follower quest forces the hired actor into its follower alias. That alias holds the
current follower faction. Each follower topic, such as follow, wait, trade, and dismiss, needs that
faction, so the actor offers them only while in the alias.

## Fill types

Specific Reference (`ALFR`) and Specific Location (`ALFL`) fill. From Event fills when the
[story manager](story-manager.md) starts the quest: `ALFD` names the event data member, and
a reference alias takes a reference member while a location alias takes a location member.

Unique Actor (`ALUA`) names an `NPC_` base. The reference comes from the `LCUN` lists of the
`LCTN` records, which pair each unique base with its placed actor. Those lists cover 2,741 of the
2,900 Unique Actor aliases in `Skyrim.esm`. They miss some actors, such as `Ralof` and `Hadvar`.
The game fills a Unique Actor alias only from these lists.

Location Alias Reference (`ALFA` plus `ALRT`) names a location alias and a location ref type
(`LCRT`). The reference comes from that location's `LCSR` and `ACSR` lists: the first one of that
type that no other alias of the quest holds. The opening's cart drivers fill this way: two
`MQ101CartDriver` entries in `HelgenLocation` fill `ImperialSoldier01` and `ImperialSoldier02`.
The location alias must come earlier in the list, as `Helgen` does in `MQ101`. When the location
lists no free reference of the type, its child locations are searched: every location whose
`PNAM` chain reaches it, nearest first. A miss in the whole tree fails a required alias.

Create Reference to Object (`ALCO` plus `ALCA`) makes a new reference of the `ALCO` base
([Quest Alias Tab](https://ck.uesp.net/wiki/Quest_Alias_Tab)). The low 16 bits of `ALCA` name the
alias to create at, and bit `0x8000` switches "create at" to "create in". `Skyrim.esm` has 630
such aliases: 441 create at and 189 create in, and 365 of them create an `NPC_`. The Helgen
headsman of `MQ101` is one.

External Alias Reference (`ALEQ` plus `ALEA`) takes whatever alias `ALEA` of quest `ALEQ` holds when
this quest starts ([Quest Alias Tab](https://ck.uesp.net/wiki/Quest_Alias_Tab)). It fails when that
quest is not running, its alias is empty, or the reference is inside a container. The location form
fills from a location alias the same way. `MQ101DragonAttack` takes `Alduin`, `Ralof`, `Hadvar`, and
the prisoners from `MQ101` this way. A required alias that stays empty stops the start, as other
required aliases do. The "Allow Dead" and "Allow Disabled" rules do not apply to this fill.

The search for a Find Matching Reference alias, and the flag rules of each fill type, are on
the [quest alias search](alias-search.md) page.
