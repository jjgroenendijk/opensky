---
type: Game Behaviour
title: Quest state
description: Running and completed flags, reached stages and objectives with their cited rules, and how reference and location aliases are filled, cleared, and read.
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
  running. How a quest stops is on [stopping a quest](start-and-stop.md#stopping-a-quest).
- The three objective flags are independent. `SetObjectiveDisplayed`, `SetObjectiveCompleted`, and
  `SetObjectiveFailed` each take their own Bool, and none clears another.

Skyrim starts quests through story manager events (the `QUST` `ENAM` event and the `SMEN`, `SMQN`,
and `SMBN` node tree), in the start-game pass, and by scripts
([which starts are queued](start-and-stop.md#which-starts-are-queued)).

Setting a stage on a stopped quest starts it, as the [Quest Stages
Tab](https://ck.uesp.net/wiki/Quest_Stages_Tab) says of setting a stage.

## Starting and stopping

A start never happens inside a script's call: the request waits in a queue, the aliases fill, and
the start-up stages run on a later frame. A stop runs the shut-down stages first and empties the
aliases at its end. The phases, their frames, and what each call answers are on [quest start and
stop](start-and-stop.md).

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
'filled' until the quest starts running". So starting fills, and stopping clears. Starting a quest
that already has a table changes nothing, so a second `Start` never moves an alias a script is
holding.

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
- Most searches do not fill two aliases of one quest with the same reference: "Normally, the game
  will not fill two aliases on the same quest with the same reference". The flag that allows it is
  checked on the second alias. Only [some fill types](alias-fills.md#the-reuse-rule) have this rule.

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

The fill types and the rules of each are on [quest alias fills](alias-fills.md). The search for a
Find Matching Reference alias is on the [quest alias search](alias-search.md) page.
