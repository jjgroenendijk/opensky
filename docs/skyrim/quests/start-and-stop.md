---
type: Game Behaviour
title: Quest start and stop
description: How a quest start is asked for, queued, and run, how a quest stops, what each script call answers in every phase, and what Reset does.
tags: [engine, quests, aliases, papyrus]
---

# Quest start and stop

This page belongs to [quest state](state.md). The [story manager](story-manager.md) page says which
quest an event starts, and [alias fills](alias-fills.md) says how the aliases fill.

## Which starts are queued

These starts go into a queue. The quest never starts inside the call:

- every story event, from the game, a script, or a console command that sends an event;
- `Quest.Start()`;
- `SetStage()` on a stopped quest;
- the [next quest](flags.md#next-quest) of a log entry.

These start the quest at once, with no time budget:

- the [start-game pass](story-manager.md#start-game-pass) of a new game, and the pass after a load;
- the console commands that start a quest or set a stage on a stopped quest;
- a perk's quest entry;
- `MQ101`, at the end of character start in a new game.

Showing, completing, or failing an objective never starts a quest. On a stopped quest it does
nothing. No timer starts a quest. Dialogue starts one only through the `ADIA` event, scripts, and
fragments.

The console start does nothing, with no message, on a quest with a story manager event (`QUST`
`ENAM`). The console command that sets a stage does the same, unless the quest runs. The next-quest
start does not check for an `ENAM`: such a quest can start this way, without event data.

## The queue

The queue has two lines:

- Script starts and `AFAV` events have priority. Both share one line, oldest first.
- All other events wait in the second line. One is taken at a time, and only when no priority
  entry waits.

An event sent in frame N reaches the queue late in frame N, and the queue walks the event nodes in
frame N+1. Its conditions are read at the walk, not when it is sent. The queue does not run while a
menu pauses the game. Quests that are in start-up or shut-down still go on then.

### The time budget

The queue may use 2.0 ms per frame by default. An INI setting can change it, and no shipped INI
does. The time is real time, counted from the start of the queue's work in that frame, and all
entries of the frame share it. It is checked:

- after each alias;
- after every 5 candidates of a Find Matching Reference search;
- before search step 3 of the [alias search](alias-search.md);
- after each finished queue entry.

When the budget is used up, the fill goes on from the same alias in a later frame. Only one quest at
a time waits like this, and the other entries wait behind it.

- A waiting fill of a script start or of an `AFAV` event keeps its place.
- A waiting fill of any other story event is thrown away when a script start or an `AFAV` event waits
  in the priority line. The game tests this once, at the start of the queue's work in a frame. The
  aliases are cleared, and the event goes to the back of the priority line. So it is walked again
  before the other events of the second line.
- Each queued move of the player runs the queue once with no budget, until it is empty. This is right
  after the player is placed and before the game waits for the actors to load. A fill that waits at
  that moment is thrown away, and its search starts again.
  - These moves count: a load door, also an automatic one, fast travel, a move by console, a move to
    jail, a script's `MoveTo`, and the first placement in a new game. A move inside one cell counts.
  - These do not: walking over the border of an exterior cell, fast travel on a flying dragon inside
    one worldspace, and the placement of the player by a load.
- A save does not keep how far a waiting fill got. After the load it starts again from the first
  alias, because its request is still first in the queue.

### In a save

A save keeps the entries of both lines in order, with their event data. It also keeps the events
that have not reached the queue, the lists of starting, running, and stopping quests, the pending
fragments of each quest, and the scripts that wait for a start, a stage, or a story event
([the tables](../formats/ess.md#story-manager-tables)). After the load the queue goes on, and each
script most likely gets its normal answer.

## The phases of a start

```mermaid
stateDiagram-v2
    [*] --> Stopped
    Stopped --> Queued: Start, SetStage, next quest, or story event
    Queued --> Filling: the queue reaches the request
    Filling --> Filling: time budget used up, go on next frame
    Filling --> Stopped: a required alias does not fill
    Filling --> Preparing: every alias filled, quest reset
    Preparing --> StartUp: alias references ready
    Preparing --> Stopping: Stop
    StartUp --> Running: every start-up stage fragment finished
    StartUp --> Stopping: Stop
    Running --> Stopping: Stop
    Stopping --> Stopped: every shut-down stage fragment finished
```

- **Queued.** The request lives only in the queue; the quest is unchanged. `IsRunning()` and
  `IsStarting()` are false, `IsStopped()` is true, and `GetStage()` and `IsStageDone()` still
  answer from the last run, or 0 and false for a quest that never ran.
- **Filling.** The aliases fill in list order. A failure clears the aliases, and every waiting
  script gets `false`.
- **Reset.** After the last alias fills, the quest is reset: stages not done, current stage 0,
  objectives reset, and the completed, failed, and "start shown" marks cleared. "Start shown" is
  set when an objective first shows, with the started notice (not for a miscellaneous quest); so a
  restart shows it again. `IsStarting()` is now true.
- **Preparing.** Alias references are made ready, also in unloaded cells, then "Create Reference"
  aliases are created; one with "Initially Disabled" stays disabled ([quest flags](flags.md)).
  Alias scripts then bind to their references. This usually ends on a later frame.
- **Start-up.** On the next quest update, the quest and alias scripts reset and `OnInit` is queued
  ([quest scripts](../scripting/papyrus-quests.md#instances)). A "Run Once" quest is not reset, so
  its `OnInit` does not run again. Next, a quest that a story event started gets its `OnStory`
  event; a quest started by a script gets none. Then every stage flagged "Start Up Stage" runs and
  is marked done at once, and the current stage becomes the highest of them. Stage 0 runs only when
  it has this flag.
- **Running.** Once every start-up fragment has finished, `IsRunning()` becomes true, and every
  waiting `Start()` returns `true`. With no start-up fragments, start-up and running come in
  the same update. `Start()` does not wait for `OnInit` to finish.

So a start takes at least two frames. A start by a story event has the same phases. It differs in
three ways: the walk with its conditions comes first, the event data is there for the fill, and the
quest gets an `OnStory` event. It takes at least two frames after the event:

1. In the next frame: the walk, the fill, and the reset.
2. In the frame after that, at the earliest: the script reset, `OnInit`, the `OnStory` event, and
   the start-up stages. This waits until every alias reference is ready.

## What a call answers

On a quest that is stopped or runs:

| Call | Answer |
| --- | --- |
| `Start()` on a running quest, or one in start-up | `true` at once; nothing is queued |
| `Start()` on a quest that is filling or preparing | Waits for the same start as the first caller |
| `Start()` on a "Run Once" quest that has run | `false` at once; nothing is queued. A quest counts as run once its aliases have filled and it runs |
| `Start()` on a quest with an `ENAM` | `false` at once, with the log error "attempting to start event scoped quest outside of story manager". `SetStage()` on such a stopped quest does the same |
| `Start()` otherwise | Waits; `true` when the quest runs, `false` when a required alias does not fill. The quest's story manager conditions are not checked |
| `SetStage()` on a stopped quest | Queues the start; the log adds " (quest will be started first)". The stage is set when the quest runs, in the same frame, after the start-up stages. The call returns once that stage's fragments have finished, or `false` when the start fails. On a "Run Once" quest that has run it returns `false` at once |

`SetStage()` also answers `false` when the stage does not exist, when it is done and the quest
does not allow repeated stages, and when the stage has no log entries; the stage is still
marked done then.

A second `Start()` before the queue reaches the first queues a second request, which finds the
quest started and does nothing. Both scripts get the one result.

While a start is on its way:

| Call | Queued or filling | Preparing | Start-up |
| --- | --- | --- | --- |
| `SetStage()` | Queues another request and waits. The stage is set after start-up | Waits in the same way, then sets the stage | Sets the stage at once and returns `true` after its fragments end, also from `OnInit` or a start-up fragment |
| `SetStage()` on a quest with an `ENAM` | The error, and `false` at once | As above | As above |
| `SetObjectiveDisplayed()` | Does nothing, with no error | Works at once, with journal entry and notice | Works at once |
| `Stop()` | Does nothing; the quest still starts | Clears the running mark. The shut-down stages run at the next quest update | The same as in preparing |

- `SetObjectiveCompleted()` and `SetObjectiveFailed()` follow the row of `SetObjectiveDisplayed()`.
- On a completed quest, `SetObjectiveDisplayed()` and `SetObjectiveFailed()` do nothing. An
  objective number that does not exist gives an error.
- When the quest is stopped before start-up ends, a waiting `Start()` or `SetStage()` returns
  `true`, but the stage is not set.
- After a `Stop()` in preparing, the `OnInit` of that start and the start-up stages never run.

## Stopping a quest

`Stop()` clears the running mark and returns. The script does not wait. It does nothing on a quest
that does not run. No stage stops a quest by itself, not even one flagged "Shut Down Stage" ([stage
flags](flags.md#stage-flags)). A quest with "Stop quest on scene end"
stops in the same way.

| Moment | `IsRunning` | `IsStopping` | `IsStopped` | `GetStage` | Aliases |
| --- | --- | --- | --- | --- | --- |
| Just after the call | false | false | true | same | still filled |
| From the next quest update | false | true | false | highest stage reached | still filled |
| After the end | false | false | true | same, until the next start | empty |

A quest stopped during start-up shows `IsStopping()` true at once, and runs its shut-down stages one
update later.

1. **At the next quest update**, also while a menu pauses the game, every shut-down stage that is
   not done runs, in stage order. A done one runs again only when the quest allows repeated stages.
   Each is marked done at once.
2. **When all pending fragments have finished**, the stop ends. With no fragments this is the
   same update; otherwise it is the first update after the last one. Only the fragments of stages
   flagged start-up or shut-down are pending. It does not matter who set the stage: a script's
   `SetStage()` on a flagged stage of a running quest counts too. A fragment of another stage
   does not hold up the stop.
3. **The end** goes in this order:
   - the quest's scenes stop;
   - its reservations end;
   - references that still load for an alias are given up;
   - the reference aliases empty one by one, and each takes back its factions and spells, and its
     display name when the alias has [that flag](flags.md#alias-flags);
   - the references the quest held are released;
   - the location aliases empty, and the event data is dropped;
   - the update, animation, and other registrations of the quest's scripts end
     ([quest scripts](../scripting/papyrus-quests.md#after-a-stop)), and waiting callers go on;
   - the text data of the run is deleted, unless [it is kept](flags.md#stage-flags).

Between `Stop()` on a running quest and the next quest update, objective calls do nothing. While the
shut-down stages run, they work.

### References a quest created

The game deletes and disables no reference that a "Create Reference" alias made. The stop only
releases the quest's hold on it, for "create at" and "create in" alike:

- In a loaded cell it stays as it is. In a cell that is not loaded it is saved and leaves memory,
  and it is there again when the cell loads.
- An item in an inventory stays, also in the player's. It loses its tie to the alias, and its alias
  name when the alias has that flag.
- A living or dead actor follows the same rules, but is released a little later, in the main game
  step.
- A reference that a script already told to delete was only waiting for the quest's hold. It goes
  away once it is released and has no 3D.

### Calls while a quest is stopping

| Call | What happens |
| --- | --- |
| `Start()` | Waits until the stop has ended, then returns `true`. See below |
| `SetStage()` | The same wait and the same `true`, and the stage is not set |
| `Start()` or `SetStage()` on a quest with an `ENAM` | The error, and `false` at once |
| `Start()` or `SetStage()` on a "Run Once" quest | `false` at once; nothing is queued |
| `Stop()` | Nothing |
| `Reset()` | Clears stages, objectives, completed, and failed at once. For a start-game quest it also begins a start, but the ending stop clears the running mark again, and the quest shuts down once more |
| A story event | The walk skips the quest |

A `Start()` that waits returns `true`, but the quest does not always start. In one
frame of the running game the order is: scripts, then the start requests, then the starts and stops,
then new requests go into the queue.

- **No shut-down stage has a fragment**, and a script calls `Stop()` and `Start()` in frame N. The
  stop ends in frame N, and its end wakes the waiting `Start()`. In frame N+1 the queue reads the
  request. The quest is free, so it starts.
- **A shut-down fragment still runs**, and `Start()` is called in frame K. The fragments of the
  shut-down stages start one frame after those stages at the earliest. The queue reads the request
  in frame K+1. When the stop has not ended by the end of frame K, the request is dropped. The stop
  ends later, and `Start()` returns `true` without a start. There is one exception. When no alias
  of the quest is filled and no event started it, the game tries the fill again. If a required
  alias fails, `Start()` returns `false`; if the fill works, the request is still dropped.

**A pending fragment must not call `Start()` or `SetStage()` on its own stopping quest.** The stop
waits for the fragment, and the fragment waits for the stop. Neither wait has a time limit, so the
call never returns. The quest stays stopping with its aliases filled, and a `Start()` from another
script most likely waits for ever too. The same happens in a start-up fragment that first calls
`Stop()`, and in a function of another script that the fragment waits for. Only the cases above
that answer at once, and the failed second fill, end it. A fragment of a stage without the start-up
or shut-down flag is safe, and so is an event handler or a timer.

The console start does not wait for a stop. A console stop and start in one frame start the quest at
once, and the shut-down stages of the stopped run never run. A "Run Once" quest does not start
again.

When the stop is already over at the call to `Start()`, it is a normal start. While a menu pauses
the game the stop goes on, but the requests wait.

## Reset

`Quest.Reset()` does not wait, and it uses no queue. It always marks every stage not done, sets the
current stage to 0, hides all objectives, and clears the completed, failed, and "start shown" marks.
Then it depends on the quest:

| Quest | What also happens |
| --- | --- |
| Running, not start game enabled | It stops. The shut-down stages run inside the call, and the aliases empty at the next quest update. Until then `IsStarting()` is true and `IsRunning()` is false. It does not start again |
| Running, start game enabled | Nothing more: no new fill, no `OnInit`, no start-up stages |
| Stopped, not start game enabled | Nothing more |
| Stopped, start game enabled | It starts again without an alias fill, so its aliases stay empty. `OnInit` and the start-up stages run |

Script variables reset only in the last case, and not for a "Run Once" quest. A reset of a completed
quest lowers "Quests Completed" and the stat of its type by 1, except for a miscellaneous quest.
