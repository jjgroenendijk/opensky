---
type: Game Behaviour
title: Story manager
description: How game events walk the story-manager tree and start quests, the event data conditions read, and the start-game pass that starts the Start Game Enabled quests.
tags: [engine, quests, conditions, papyrus, runtime-state]
---

# Story manager

The story manager starts quests when something happens in the game, such as a kill or a
change of location. Each kind of event has a tree of nodes; the record layout is on the
[story manager records](../formats/story-manager.md) page. This page also covers the start-game
pass, which starts the quests with the Start Game Enabled flag.

Sources: the Creation Kit wiki, <https://ck.uesp.net/wiki/Story_Manager>, "SM Event Node",
"SM Branch Node", and "SM Quest Node", and xEdit `dev-4.1.6` `wbEventMemberEnum` for the event
data members.

## The walk

An event fires with its four-character code and its data. The walk visits the event nodes
for that code in tree order, and each node's children in sibling order:

1. A node whose conditions fail is skipped with its whole subtree.
2. An event or branch node tries its children in order until one consumes the event.
3. A quest node tries its quests. A quest may start when all of these hold:
   - it is not starting, running, or stopping, and this event did not start it already. A quest
     counts as starting once its aliases have filled;
   - its reset wait has passed;
   - it is not a "Run Once" quest that this node started before;
   - its own story-manager conditions (`QUST` after `NEXT`) pass.

   Starting fills the quest's aliases from the event data.
4. A quest node starts one quest, or up to its "number of quests to run" when flag 0x40000 is
   set.
5. A quest node that started a quest consumes the event, and the walk stops. With flag 0x20000
   (shares event) it does not, so the walk goes on to the next sibling.
6. Flag 0x01 (random) picks one of the quests that may start, each with the same chance. A
   quest that fails to start is dropped and the node picks again. Without the flag the quests
   are tried in list order.

A quest node with a maximum of concurrent quests (`XNAM`) stops when that many of its quests
are starting, running, or stopping. 0 means no limit.

### Reset wait

A quest entry waits only when its `FNAM` bit 0x1 is set or it has an `RNAM`. `FNAM` gives a
wait of 24 game hours, and `RNAM` replaces that with its own hours. An entry with neither has
no wait. The clock is the `GameDaysPassed` global: the wait has passed when the days since the
node last started the quest are at least the hours divided by 24.

Example: an entry has `RNAM` 12. The node starts the quest at day 3.0. The quest ends at once.
The node may start it again from day 3.5.

### Do all before repeating

With flag 0x10000 the node skips every quest it has started before. When nothing could start, and no
quest the node started has a reset wait, the node forgets those starts and tries once more. So each
quest runs once before any runs a second time. A start with a reset wait is never forgotten in this
way.

Flag 0x02, "warn if no child quest started", has no known effect in the game.

## Event data

| Member | Meaning |
| --- | --- |
| `R1`, `R2` | Actor 1 and actor 2, references |
| `L1`, `L2` | Location 1 and location 2 |
| `K1` | Keyword |
| `F1` | Form |
| `O1` | Created object, a reference |
| `Q1` | Quest |
| `V1`, `V2` | Value 1 and value 2, numbers |

A condition with run-on type 7 (event data) runs on the reference member its parameter 3
names. `GetEventData` (576) compares a member with a form (`IsID`), reads a value, or tests
the keyword ([conditions](../scripting/conditions.md)). Outside a walk, both fail as unresolved.

## Events and their data

Each event has a Creation Kit wiki page, such as <https://ck.uesp.net/wiki/Kill_Actor_Event>. The
wiki lists the data in order, without the member names. The vanilla nodes show the members: the
`KILL` nodes test the player in `R2`, and the `AIPL` nodes test a container base in `R2`.

| Code | When | Data |
| --- | --- | --- |
| `KILL` | An actor dies | `R1` victim, `R2` killer, `L1` victim's location, `V1` crime status, `V2` victim's rank toward the killer |
| `CLOC` | The player's location changes | `R1` player, `L1` old location, `L2` new location |
| `SCPT` | A script calls `Keyword.SendStoryEvent()` | `K1` the keyword, `L1`, `R1`, `R2`, `V1`, `V2` from the call |
| `SKIL` | A player skill gains a level | `R1` player, `V1` the skill's actor-value index |
| `LEVL` | The player gains a level | `R1` player, `V1` the new level |
| `CRFT` | The player crafts an item | `R1` player, `R2` workbench, `O1` the created base object |
| `ASSU` | An assault is reported | `R1` victim, `R2` attacker, `V1` crime |
| `ADCR` | A crime costs crime gold | `R1` victim, `R2` criminal, `F1` crime faction, `V1` gold, `V2` crime type |
| `ARRT` | A guard is about to confront a criminal ([below](#the-arrest-event)) | `R1` guard, `R2` the criminal, who can be an NPC, `V1` crime type |
| `JAIL` | The arrest sends the player to jail | `R1` guard, `F1` crime faction, `V1` bounty |
| `ESJA` | The player leaves the jail cell without serving | `R1` player, `F1` crime faction |
| `STIJ` | The player serves a sentence | `F1` crime faction, `V1` bounty, `V2` days |
| `CAST` | The player casts a spell | `R1` player, `R2` aimed target, `F1` spell |
| `AIPL` | The player takes, steals, pickpockets, or buys an item | `R1` owner, `R2` source container, `L1` player's location, `F1` base item, `V1` acquire type ([below](#items-the-player-gets-and-drops)) |
| `REMP` | The player drops an item | `R1` player, `R2` the dropped reference, `F1` base item, `V1` 4 |
| `CHRR` | A script changes a relationship rank | `R1`, `R2` the actors, `V1` old rank, `V2` new rank |
| `ADIA` | Two actors start a conversation | `R1` the speaker, `R2` the listener |
| `AHEL` | An actor says hello in passing | `R1` the walker, `R2` the actor greeted |
| `DEAD` | An actor finds a dead body | `R1` the finder, `R2` the body |
| `NVPE` | The player gets a shout it did not know, or any actor learns a voice power | `R1` the actor, `F1` the shout or voice power |
| `INFC` | `AddSpell` gives any actor a disease it had no live effect of | `R1` the actor, `F1` the disease |
| `CURE` | `RemoveSpell` with a disease, on any actor | `F1` the disease |
| `PFIN` | The player pays a fine | `R1` player, `R2` the guard who confronted the player, `F1` crime faction, `V1` bounty |
| `TRES` | The player enters a cell they may not be in, or a witness reports a trespass | `R1` the witness or none, `R2` player, `V1` the crime gold, 0 on entry |
| `QSTR` | A script starts a stopped quest with `Start()` or `SetStage()` | `Q1` the quest |

`KILL` crime status is 0 (not murder), 1 (murder), or 2 (murder that cost crime gold). A death is
murder when the player struck the victim first ([crime](../crime/bounty.md)). The rank is the
victim's rank toward the killer, 0 when no relationship names the pair. The crime type is 0 steal, 1
pickpocket, 2 trespass, 3 assault, 4 murder, 5 escape from jail, 6 werewolf. The acquire type is 1
steal, 2 buy, 3 pickpocket, 4 pick up, 5 container, 6 dead body. The remove type is 4 dropped, 5
given, 6 put in a container, and the game sends only 4.

`ADIA`, `AHEL`, and `DEAD` come from the [social pass](../dialogue/random-conversations.md).
`TRES` leaves `L1` unset, so it gets the location of the witness, or of the player on entry.
`QSTR` walks no event node.

`SKIL` fires once when one use raises a skill by more than one level, as the wiki says.

`PFIN`, `INFC`, `CURE`, and `QSTR` have no node in `Skyrim.esm`, so they start nothing there;
they fire for mods. `STIJ` (served time) has no vanilla node either, but it fires when a
sentence is served ([jail](../crime/jail.md)). `AFAV`, `LOCK`, `BRIB`, `INTM`, `FLAT`, and `PRFV`
reach a quest only from a script.

### Which events the game sends

The game itself sends these events, each from the system named:

| Code | Sent from |
| --- | --- |
| `KILL` | An actor's death. A murder crime is made in the same step |
| `ASSU` | An assault |
| `CLOC` | An actor's location change |
| `SCPT` | `SendStoryEvent` and `SendStoryEventAndWait`, which fail with an error before the start-up quests are set up |
| `ADIA` | Dialogue, including a conversation one NPC starts with another |
| `AHEL` | A new head-tracking target ([hellos in passing](../dialogue/random-conversations.md#hellos-in-passing-ahel)) |
| `AIPL`, `REMP` | [An item the player gets or drops](#items-the-player-gets-and-drops) |
| `CRFT` | Alchemy, enchanting, and smithing, both making and improving |
| `INFC`, `CURE` | A script's `AddSpell` or `RemoveSpell` with a disease, on any actor. `INFC` only when the actor had no live effect of it and one landed. `CURE` also when the actor did not have it. A contracted disease, a Cure Disease effect, and `DispelSpell` send nothing ([diseases](../magic/diseases.md)). Data: `INFC` has `R1` the actor and `F1` the disease; `CURE` has only `F1` |
| `NVPE` | The player gets a shout it did not know, or any actor gets a voice power spell. Data: `R1` the actor, `F1` the shout or voice power |
| `DEAD` | An actor reacts to a body it detects ([finding a body](../dialogue/watching-and-bodies.md#finding-a-body-dead)) |
| `SKIL`, `LEVL` | A skill level, and a player level |
| `CHRR` | A relationship rank change, by a script or by the game |
| `PFIN` | The player pays a fine, before the gold is taken and the bounty cleared. Data: `R1` the player, `R2` the guard in the conversation, `F1` the crime faction, `V1` the bounty |
| `JAIL`, `STIJ`, `ESJA` | Going to jail, serving time, and escaping |
| `TRES` | A trespass, in two ways below |
| `ADCR` | A crime when it becomes final ([crime reports](../crime/reports.md)) |
| `ARRT` | The [arrest step](#the-arrest-event) of a guard |
| `CAST` | A spell cast |
| `QSTR` | A quest start that is not immediate, below. Data: `Q1` the quest |

The game never sends `AFAV`, `LOCK`, `INTM`, `BRIB`, `FLAT`, or `PRFV`. These reach a quest only
through `SendStoryEvent` from a script.

`TRES` comes from two places:

- The player enters a cell they may not be in. A trespass crime is made, and `TRES` fires once
  for that entry, with no victim: `R2` the player, `L1` the cell's location, `V1` 0.
- A witness or an owner reports a trespass: from a door or an activator the player uses, or from
  a trespass package. Data: `R1` the witness, `R2` the player, `L1` the player's location, `V1`
  the crime value.

`QSTR` is the story manager's own way to start a quest later. The start goes into the story
manager's queue, and when the queue reaches it, the quest starts at once, without a walk of the
event nodes. The queue spreads its work over frames. What the script sees while it waits, and
what each call answers, is on the [quest state](start-and-stop.md#the-phases-of-a-start) page.
These starts go through `QSTR`:

- `Quest.Start()` from a script. It is latent: the script waits for the start. An event-scoped
  quest refuses it with the error "attempting to start event scoped quest outside of story
  manager".
- `SetStage()` on a quest that is stopped. The log says the quest "will be started first".
- The [next quest](flags.md#next-quest) of a log entry.

Console starts, perk quest entries, the character creation quest at a new game, the restart of
running quests after a load, and starts by the story manager walk itself start the quest directly
and send no `QSTR`.

At a new game and after each load, the [start-game pass](#start-game-pass) starts the quests
that are start game enabled ([quest flags](flags.md#quest-flags)) directly. No `QSTR` is
sent and no event node is walked.

```mermaid
flowchart LR
    G[Game systems] -->|KILL, CRFT, ADCR, ...| S[Story manager walk]
    P[Papyrus SendStoryEvent] -->|any event, also LOCK, BRIB, INTM, FLAT, AFAV, PRFV| S
    S --> Q[Start the quest of the first node that passes]
```

### SendStoryEventAndWait

`Keyword.SendStoryEventAndWait()` returns when the walk of its event is done. It gives `true` when
at least one quest was picked, its aliases filled, and its start began. This is before the quest's
`OnInit` and before `IsRunning()` is true.

### Events before the start-game pass

Before the [start-game pass](#start-game-pass) of a new game is done, both natives drop the event, and
`SendStoryEventAndWait` gives `false` at once. Both write the same error with its stack lines. The
text has no "AndWait" for the second one:

```text
error: Cannot SendStoryEvent before start up quests have been initialized.
```

### Items the player gets and drops

Both events come once per action, for any stack size. "Take all" sends one per stack. Items in a
quest alias follow the same rules.

| How the player gets the item | `V1` | `R1` owner | `R2` container |
| --- | --- | --- | --- |
| Picks up an item without an owner, or one the player may take | 4 | None | None |
| Picks up an item another actor or faction owns | 1 | The owner, by the rule below | None |
| Takes from a container, owned or not, also by stealing | 5 | The owner, by the rule below | The container |
| Trades with a living follower | 5 | The follower | The follower |
| Takes from a corpse | 6 | An actor with the corpse's base | The corpse |
| Pickpockets, only on success | 3 | An actor with the victim's base | The victim |
| Buys | 2 | None | None |

Harvesting, crafting, and `AddItem` from a script send no `AIPL`. An item in a container that has a
reference of its own, such as some quest items, counts as a pick-up. "May take" covers an item that
the player or a faction of the player owns, and a cheap item that a friend allows.

`REMP` comes only when the player drops something. Selling, storing, eating, drinking, the use of
ingredients or arrows, crafting, and `RemoveItem` from a script send nothing.

**The owner.** The event needs an actor, but an owner is an actor base or a faction. The game
searches the list of actors with full AI processing and takes the first match in the order of that
list. It is not the closest one. For a container there is no test whether the player may take the
item, so the search runs for any owner.

An actor joins the end of the list when it rises to the High
[process level](../ai/ai-process-levels.md). When one leaves, the last actor of the list takes its
place, and the others do not move. So the list is in order of arrival only until the first one leaves.
The player is not in the list.

Example: A, B, C, and D rise in this order, and A leaves. The list is then D, B, C.

- For an actor base, it is the first actor with that base. For a leveled actor, the base before the
  roll counts too. A dead, disabled, or unconscious actor can match. Only an actor that is still
  being set up is refused. Without a match the owner is `None`.
- For a faction, it is the first actor that is in the faction by its base record, with rank 0 or
  more, and that is not dead or unconscious. A disabled one can match, and faction changes by a
  script do not count. Without a match the game walks all `NPC_` records in data order. It takes the
  first unique actor in memory that is in the faction now, script changes included. A dead,
  disabled, or unloaded one can match here. Else the owner is `None`.
- For a container that is an actor, the search uses the base of that actor. So with several actors
  of one base it can give another one than the one the player opened.

A reference takes the first owner that this search finds:

1. Its own owner. For an actor the search ends here.
2. For a load door, the owner of the door at the other end.
3. For an activator, a door, or furniture the search ends here.
4. The owner of its encounter zone. The zone is the reference's own, else the cell's, else the
   worldspace's. The parent worldspace is not asked. The "no zone" record stops the search for a zone.
5. The owner of its cell: the cell's own, else that of the cell's zone.

The other story events do not use this search. `ADCR`, for example, carries the real actors of the
crime. The crime rules use the same kind of search to choose the victim of a crime
against a faction.

### The arrest event

`ARRT` comes before any answer of the player, so it does not mean that the player accepted. The
arrest step of a guard sends it each time all of these hold:

- the criminal is known, and the guard is within 500 units;
- the guard is in its arrest behaviour;
- the player is not marked as being arrested yet.

The event comes before the test whether the criminal owes anything, and before the test whether the
talk can open. So it repeats at every AI update of the guard while the talk cannot open, for example
because another talk is open. When the arrest talk opens, the player gets the mark and the event
stops.

The conditions are tested again at every repeat. A repeat never starts a quest that is starting,
running, or stopping. It can start another quest of the node when the conditions pass and the node's
limit is not reached. After the quest has stopped, a repeat can start it again, unless "Run Once" or
its reset wait blocks it. When a fill failed, the next repeat tries again.

`V1` is the newest crime this guard took, and not the worst crime in the hold. Each guard keeps a
list of the crimes it is chasing, with the newest in front. The save keeps the list, and a load
turns its order round. So after a load, `V1` is the oldest crime, and another save and load turns it
back. A guard that chases only for an old bounty has an empty list, and `V1` is 0, the same number
as theft. `V1` is never 5, because an [escape](../crime/jail.md#escape) makes no crime.

## Papyrus events for a started quest

When an event node starts a quest, the quest's scripts attach first. Then each script hears
the matching `OnStory` event, with the event data as its arguments.

| Code | Papyrus event | Arguments |
| --- | --- | --- |
| `KILL` | `OnStoryKillActor` | `R1` victim, `R2` killer, `L1`, `V1` crime status, `V2` relationship rank |
| `CLOC` | `OnStoryChangeLocation` | `R1`, `L1` old, `L2` new |
| `AIPL` | `OnStoryAddToPlayer` | `R1` owner, `R2` container, `L1`, `F1` item, `V1` acquire type |
| `ASSU` | `OnStoryAssaultActor` | `R1` victim, `R2` attacker, `L1`, `V1` crime |
| `ADCR` | `OnStoryCrimeGold` | `R1` victim, `R2` criminal, `F1` faction, `V1` gold, `V2` crime type |
| `SKIL` | `OnStoryIncreaseSkill` | the skill name as a string |
| `SCPT` | `OnStoryScript` | `K1`, `L1`, `R1`, `R2`, `V1`, `V2` |

The skill name drops spaces and hyphens, as in `OneHanded`. Archery is sent as `Marksman`
and Speech as `Speechcraft`, the names `Actor.GetActorValue` uses [likely].

Every one of the 30 event codes has such an event. The names after `OnStory` are:

- `KillActor`, `AssaultActor`, `ChangeLocation`, `Script`, `Dialogue`, `Hello`, and `ActivateActor`
  (`AFAV`);
- `AddToPlayer`, `RemoveFromPlayer`, `CraftItem`, `PickLock`, `Infection`, `Cure`, `NewVoicePower`,
  and `DiscoverDeadBody`;
- `IncreaseSkill`, `IncreaseLevel`, `RelationshipChange`, `IntimidateNPC`, `BribeNPC`, `FlatterNPC`,
  and `PlayerGetsFavor`;
- `PayFine`, `Jail`, `ServedTime`, `EscapeJail`, `Trespass`, `CrimeGold`, `Arrest`, and `CastMagic`.

## Start-game pass

The game starts every quest whose `QUST` `DNAM` has bit `0x0001`, Start Game Enabled. When the
data loads, a quest with a story manager event (`ENAM`) loses that bit, so it never counts.
Bit `0x0010` in the file is overwritten at load. The `.seq` files play no part: they only decide
which topic responses load at once ([start-game quest lists](../formats/seq.md)).

- **New game.** The pass runs once per game, on the first placement of the player, during the first
  loading screen, just before the player is placed in the cell ([new game
  order](../scripting/script-lifetime.md#the-order-in-a-new-game)). It visits the quests in data
  order. Each start-game quest fills its aliases with no time budget. When the fill succeeds, the
  quest is marked as run and running, and it joins the quests whose start-up (script reset,
  `OnInit`, start-up stages) runs later. When a required alias does not fill, the quest does not
  run, and nothing tries again in that session. A "pass done" mark is then set, and the save keeps
  it, so the pass never runs again in that game.
- **After a load.** A second pass visits every start-game quest. It skips a quest that the save
  has a "quest flags changed" record for, and one that is in the story manager's start, run, or
  stop lists. Every other start-game quest fills once and starts, in data order, with no time
  budget and with the reserved rule on. This starts the quests of a plugin added after the save,
  and tries again a quest whose fill failed before, once per load. A quest that ran in the save
  has such a record, so a plugin update that adds the flag to it does not start it. This pass has
  no mark: it runs at the end of every load. The start-up stages follow in the next quest update.

The install has 443 such quests, 299 of them in `Skyrim.esm`. None has an `ENAM`.
`CWSharedCombatInfos` has bit `0x0001` without `0x0010`, and it counts.

## State

Each node keeps the time of the last start for each of its quests, in `GameDaysPassed`. 0 means
never, and the save keeps the value. It is written when the alias fill succeeds, not at the pick,
and it does not wait until the quest runs. A failed fill writes nothing. A fill that waits for the
[time budget](start-and-stop.md#the-time-budget) writes it when it succeeds later.

The reset wait and "do all before repeating" read this time. For the walk, "Run Once" means that
this node has a start time for the quest. The walk does not read the quest's own mark that it has
run. That mark stops `Start()`, the console start, and the next-quest start.

The save also keeps the waiting events and starts, and the quests that start, run, or stop
([in a save](start-and-stop.md#in-a-save)).
